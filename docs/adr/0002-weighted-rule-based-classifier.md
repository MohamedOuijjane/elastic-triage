# 2. Weighted rule-based classifier

Status: accepted

## Context

Tickets must be classified predictably, with an explanation, at a cost low enough that CPU per request is dominated by the HTTP stack. A first version used first-match-wins by priority, which misclassifies tickets that mention a minor keyword of a high-priority category next to several strong keywords of another.

## Decision

Weighted keywords per category, summed; highest score wins; ties broken by a fixed priority (SECURITY, BILLING, TECHNICAL). Confidence is the winner's share of the total matched weight. Rules live in configuration with a version string returned in every response.

## Consequences

- Every decision is explained by `matchedRules` and reproducible from the ruleset version.
- Weights need tuning; the data-driven test cases protect the expected outcomes.
- No learning from data: a model could replace the `Classifier` behind the same use case.
