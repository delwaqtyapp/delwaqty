"""Tests for the dump-to-inventory converter.

The converter is the only thing standing between a schema dump and a parity
verdict, so the cases that matter are the ones where it could quietly compare a
smaller database than the dump describes: a body it could not read, a signature
it could not parse, and the argument defaults that must not be part of the
identity the tool matches.
"""
import importlib.util
import json
import pathlib
import tempfile
import unittest

SPEC = importlib.util.spec_from_file_location(
    "inventory_from_schema_dump",
    pathlib.Path(__file__).with_name("inventory_from_schema_dump.py"))
converter = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(converter)

DUMP = """CREATE OR REPLACE FUNCTION public.plain(a integer)
 RETURNS integer
 LANGUAGE sql
AS $function$
  select 1
$function$;
ALTER FUNCTION "public"."plain"(a integer) OWNER TO "postgres";
CREATE OR REPLACE FUNCTION public.with_default(a integer, b text DEFAULT 'x'::text)
 RETURNS integer
 LANGUAGE sql
AS $function$
  select 2
$function$;
CREATE OR REPLACE FUNCTION realtime."cast"(val text, type_ regtype)
 RETURNS text
 LANGUAGE sql
AS $function$
  select 3
$function$;
"""


class ConverterTest(unittest.TestCase):
    def test_a_default_is_not_part_of_the_signature(self):
        rows = converter.parse(DUMP, {"public"})
        self.assertIn("with_default(a integer, b text)", rows)
        self.assertNotIn("with_default(a integer, b text DEFAULT 'x'::text)", rows)

    def test_schema_filter_and_quoted_names(self):
        rows = converter.parse(DUMP, {"public"})
        self.assertEqual(len(rows), 2)
        self.assertIn("cast(val text, type_ regtype)", converter.parse(DUMP, {"realtime"}))

    def test_a_comma_inside_a_default_does_not_split_the_arguments(self):
        args = converter.identity_args("a numeric DEFAULT 1.5, b text DEFAULT 'x,y', c integer")
        self.assertEqual(args, "a numeric, b text, c integer")

    def test_a_function_with_no_readable_body_is_refused(self):
        truncated = DUMP.replace("AS $function$\n  select 1\n$function$;", ";")
        with self.assertRaises(SystemExit) as caught:
            converter.parse(truncated, {"public"})
        self.assertIn("dollar-quoted body", str(caught.exception))

    def test_the_same_signature_twice_is_refused(self):
        with self.assertRaises(SystemExit):
            converter.parse(DUMP + DUMP, {"public"})

    def test_the_output_is_the_shape_db_parity_reads(self):
        with tempfile.TemporaryDirectory() as tmp:
            src = pathlib.Path(tmp) / "dump.sql"
            src.write_text(DUMP)
            out = pathlib.Path(tmp) / "inv.json"
            import sys
            argv = sys.argv
            sys.argv = ["x", "--in", str(src), "--out", str(out)]
            try:
                self.assertEqual(converter.main(), 0)
            finally:
                sys.argv = argv
            doc = json.loads(out.read_text())
        self.assertEqual(len(doc), 1)
        self.assertEqual(doc[0]["n"], 2)
        self.assertIn("plain(a integer)\t", doc[0]["blob"])


if __name__ == "__main__":
    unittest.main()
