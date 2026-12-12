# `qa/fixtures/api_erf/` — a captured response from a SECOND NADA deployment

One file, `catalog/search.json`, captured verbatim on 2026-08-17 from

    https://erfdataportal.com/index.php/api/catalog/search?format=json&ps=3

the Economic Research Forum's catalogue, which ships in
`stata/src/registry/catalogs.yaml` as `erf`.

## Why a second deployment needed its own fixture

`qa/fixtures/api/` and `qa/fixtures/api_live/` both carry an IHSN-shaped
envelope, and IHSN writes its counts as bare JSON numbers:

    "found":13027

ERF, FAO and India all quote theirs:

    "found":"209"     "total":"209"     "limit":"3"     "id":"118"

Both are valid JSON and NADA's own clients accept either, so this is a
difference between deployments rather than a defect in any of them. But
`__dtlb_json scalar ..., number` matches `"key"[ ]*:[ ]*(-?[0-9.]+)`, which
needs a digit immediately after the colon. Against a quoted count it matched
nothing, `rows_found` stayed 0, and the pager reported

    1-5 of 0    Page 1/1

for a 209-record result — on three of the four registered free catalogues, for
as long as the command has existed. Every fixture in the suite was green
throughout, because every fixture was IHSN-shaped.

That is the same failure the `data_files` golden had: a suite can only refute a
belief it encodes, and one deployment's spelling was standing in for the
protocol. Keeping a real capture from a differently-spelled server is what
makes the next such difference fail here instead of in front of a user.

## Do not tidy the quoting

`qa/test_nada_verbs.do` asserts, before it asserts anything else, that this file
still contains the literal text `"found":"209"`. Unquoting those numbers would
leave every check green while silently retiring the only fixture that
discriminates. Re-capture the file if it must change; never hand-edit it.

    curl -s 'https://erfdataportal.com/index.php/api/catalog/search?format=json&ps=3' \
      > qa/fixtures/api_erf/catalog/search.json

The response also carries an escaped double quote inside a title
(`\"IDSB-Rev.4\"`) and `"nation":"#"`, both of which are real and both of which
the parser must survive.
