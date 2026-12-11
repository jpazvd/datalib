# Captured NADA responses (contract fixtures)

Real responses from the IHSN catalogue, saved verbatim on 2026-08-17.

    source   https://catalog.ihsn.org/index.php/api
    record   BRA_2025_WBES_v01_M  (World Bank Enterprise Survey 2025, Brazil)

## Why these exist beside `qa/fixtures/api/`

The fixtures under `api/` are FICTIONAL (Arcadia, XAA) and carry deliberately
planted hazards -- a backtick, a double quote, an escaped slash -- so the
guards against them are exercised on every run.

These are the opposite and are needed for the opposite reason: a hand-authored
fixture encodes what we BELIEVE the envelope looks like, and that belief has
been wrong twice. `data_files` was authored as a JSON array carrying
`file_format`, `file_size` and `download_url`; the server returns a MAP keyed
by file id and carries none of the three, so the suite certified a contract no
deployment serves while the live path returned zero files. A captured response
cannot drift from the server in that direction.

## Rules

- **Do not hand-edit these.** Re-capture instead, and say so in the commit.
  An edited capture is a hand-authored fixture wearing a capture's authority.
- They are METADATA about a public catalogue record, not microdata: no value
  here describes a person or a household, which is why capturing verbatim is
  acceptable where it would not be for survey data.
- If the server changes shape, a re-capture is the diff that proves it.
