# Shared datalib_files conformance cases (contract v1, #159).
#
# tests/cases_files.csv pins the file NAMES one section of a vintage lists,
# spelled as stored, with `pattern` matched case-insensitively and provenance
# sidecars never listed. Python and Stata assert the same rows. The Stata leg
# used to return every name lowercased on Windows (`: dir` without
# respectcase), which no shared case caught because none compared file names.
#
# The contract pins the value set, not the container: R's data frame is
# normalised to the file names, sorted, separated by one space.

cases <- read.csv(file.path(datalib_test_repo_tests(), "cases_files.csv"),
                  colClasses = "character")
fixture <- datalib_test_fixture_root()

opt <- function(x) if (nzchar(x)) x else NULL

for (i in seq_len(nrow(cases))) {
  case <- cases[i, ]
  test_that(paste0("files ", case$case_id), {
    got <- suppressMessages(datalib_files(
      case$country, as.integer(case$year), case$survey,
      section = case$section, kind = opt(case$kind),
      collection = opt(case$collection), pattern = opt(case$pattern),
      root = fixture))
    expect_identical(paste(sort(got$file, method = "radix"), collapse = " "),
                     case$expect_values)
  })
}
