# Certificates

## supabase-root-2021.crt

Supabase's own root CA, the anchor for every `sslmode=verify-full` connection to a Supabase
database. The pooler's certificate is issued by "Supabase Intermediate 2021 CA", which chains to
this root, and **that chain is not in the public trust store** - so `verify-full` against the
system CA bundle fails with "certificate verify failed", and `require` is the only mode that
appears to work without this file. `require` encrypts and authenticates nothing, which on a job
that sends production credentials is the wrong trade.

- Subject and issuer: `CN=Supabase Root 2021 CA`, `O=Supabase Inc`, self-signed.
- Validity: 2021-04-28 to 2031-04-26.
- Downloaded from the link Supabase's dashboard shows under Database Settings -> SSL
  Configuration ("Download Certificate"): `https://supabase-downloads.s3-ap-southeast-1.amazonaws.com/prod/ssl/prod-ca-2021.crt`
- Not a secret. It is a public certificate and it is committed so the workflow does not have to
  fetch a trust anchor at run time.

**How this copy was checked, rather than trusted because of the URL it came from:** with this file
as the root, `sslmode=verify-full` connects to `aws-0-eu-north-1.pooler.supabase.com:5432` as the
read-only backup role. With the system bundle in the same place, the same connection fails with
"SSL error: certificate verify failed". A certificate that turns a failing verification into a
passing one for the real host is the root of that host's chain; the URL is provenance, the
verification is the evidence.

Rotating it: replace the file, re-run the check above, and update the dates here. If Supabase
issues a new root, the old one keeps working until 2031 but the new chain will not verify against
it, which is what the workflow's failure message should say.
