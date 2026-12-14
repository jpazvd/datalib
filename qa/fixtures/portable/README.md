# Portable fixture

A library (`lib/`), and its catalogue and index as another computer saved
them (`host-a/`): made on `HOST-A` with root `X:/lib`, network address
`//host-a.invalid/share/lib`, the library's id and the name `portable`.
`.invalid` is a reserved name, so a probe of that address fails at once
instead of waiting for a network timeout.

Stata, R and Python read `host-a/` and must find this machine's root for it
by the same rules (`internal/index_catalogue_portability_plan.md`, section
6.2, step 3). They must give the same rows and the same `abspath`, refuse
the same damaged copy, and stop the same way when nothing matches.

The files are generated, deterministically, by `make_portable.py`. Run it
again only after changing the layout it describes. `host-a/` is `-text` in
`.gitattributes`: each sidecar records the bytes of its CSV, and a reader
refuses a CSV whose bytes differ.
