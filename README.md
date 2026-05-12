# UK Parole Board Referral Eligibility Calculator

A formally-verified Ada/SPARK 2014 implementation of the pre-Parole-Board
referral eligibility gates for **Extended Determinate Sentence (EDS)** subjects
in UK criminal justice.

Chapter 4 of [The Dark Factory](https://thedarkfactory.dev)'s civic software
series, completing the MoJ trio of demonstrators alongside
[uk-hmpps-release-calculator](https://github.com/tonygair/hmpps-release-calculator)
(Chapter 1) and
[uk-hdc-eligibility-calculator](https://github.com/tonygair/uk-hdc-eligibility-calculator)
(Chapter 3).

## What it does

Given multi-source crown-data records about a subject's sentence, recall
status, probation address, and Parole Board risk assessment, the
`Decide` procedure determines whether HMPPS should refer the subject to
the Parole Board for an EDS release decision. It models the **statutory
eligibility gates only** — it does NOT model the Parole Board's actual
release decision, oral-hearing logic, victim notification, or any of the
case-management workflow surrounding an actual Parole referral.

## What's verified

- **Compile cleanliness** — `gprbuild -P parole_eligibility.gpr -gnatc` runs error-free
- **Proof discharge** — every postcondition obligation discharged by
  `gnatprove --level=0` (fast mode, no manual proof hints)
- **Behavioural correctness** — a component-tier test driver exercises
  10 cases covering every branch of the `Decision_Reason` enum, all
  passing inside the reproducible
  [`darkfactory/ada-build:debian12`](https://github.com/tonygair/ada-pipeline-demo-factory/tree/main/docker)
  build environment

## Decision_Reason enum

The `Decide` procedure returns one of seven mutually-exclusive reasons,
evaluated in the order shown (highest-precedence gate first):

| Reason | When |
|---|---|
| `Records_Disagree` | The five Subject_Id fields across MoJ / HMPPS / Probation / Parole_Board / Citizen don't all match, or MoJ and HMPPS disagree on Sentence_Start |
| `Sentence_Out_Of_EDS_Range` | Sentence length < 4 years (HDC/SDS regime) or > 25 years (IPP/Life regime) |
| `Excluded_Offence` | Offence class is one of Sexual_Offence / Terror_Offence / Life_Mandatory (statutorily excluded from this referral path) |
| `Recall_Active` | HMPPS reports recall is active (recall hearings go via a different path) |
| `Pre_Parole_Window` | As-of date is before the 26-week Parole window opens (window opens at PED − 182 days) |
| `Risk_Or_Probation_Failed` | Within the Parole window, but Parole Board risk assessment failed OR Probation reports no approved address available |
| `Eligible_For_Parole_Board_Referral` | All gates pass; refer to Parole Board for the actual release decision |

## How it was built

Spec-first. The hand-authored spec at [`factory/spec.json`](factory/spec.json)
went into [The Dark Factory](https://thedarkfactory.dev)'s `ada-verified`
forge target on the night of 2026-05-12. The
[Kevin](https://github.com/tonygair/ada-pipeline-demo-factory/tree/main/kevin)
body-fill service produced the package body, and the three-probe gate
(compile + prove + component-tier behavioural test) verified it
end-to-end in 67 seconds wall-clock — no manual intervention.

The spec, the test fixture, and both source files are in this repo.

## Background

The Dark Factory Ltd is a Sunderland-based research effort exploring
the automated creation of large systems through natural-language
specification. We work in formally-verified SPARK Ada to lift quality
questions out of the equation entirely — the compiler and prover
either accept the body against the spec, or they don't.

Contact: tony.gair@thedarkfactory.co.uk
