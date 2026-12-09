/// The font files a render harness must load before it can produce a picture worth looking at.
///
/// One list, two readers: `test/support/render_fonts.dart` loads these, and the `Test` job in
/// `.github/workflows/ci.yml` checks that every one of them exists on the runner before any test
/// runs. They were two lists for part of 2026-12-09, which is one indirection away from the defect
/// they exist to prevent: move a path here and a workflow with its own copy goes green checking a
/// file nothing reads, while the tests die in setUpAll with the message about a picture.
///
/// MaterialIcons is the one that gets forgotten, and forgetting it fails silently: every icon in
/// the picture renders as an empty box, the golden still matches, and the picture looks like a
/// widget bug rather than a missing font. That is what happened to the admin panel renders on
/// 7 Dec, where a visibility icon read as a stray checkbox next to a switch.
const renderFontPaths = <String, List<String>>{
  'Roboto': ['/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf'],
  'NotoArabic': ['/usr/share/fonts/truetype/noto/NotoSansArabic-Regular.ttf'],
  'MaterialIcons': [
    '/tmp/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
  ],
};
