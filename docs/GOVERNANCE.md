# Repository Governance and Branching Policy

**Project Title:** Opportunistic Multi-Hop Messaging System for Android Smartphones

**Competition Track:** Track B - Engineering Governance & Zero-Defect Challenge

**Governance Model:** Manual Governance

**Date:** December 14, 2026

## 1. Repository Privacy and Platform Limitations

The project repository is maintained as a private GitHub repository in accordance with the confidentiality requirements established by the capstone supervisor.

The current GitHub plan does not provide enforced repository rulesets for this private repository. Due to the team's financial constraints and academic confidentiality requirements, upgrading to a paid subscription or making the repository public is not considered appropriate.

Therefore, the team adopts a manual governance model based on agreed development rules, peer reviews, task traceability, and repository audits.

Manual governance does not provide the same technical enforcement guarantees as automated branch protection.

## 2. Branching Strategy

| Branch | Purpose |
|---|---|
| `main` | Stable and reviewed project version |
| `feature/*` | Development of new functionality |
| `fix/*` | Bug fixes |
| `docs/*` | Project and academic documentation |
| `refactor/*` | Code restructuring and maintainability improvements |
| `test/*` | Testing and verification activities |

New development must be performed in dedicated branches.

## 3. Main Branch Policy

All team members must follow these rules:

- Direct pushes to the main branch are prohibited by team policy.
- Force pushes to the main branch are prohibited.
- Changes must be submitted through pull requests.
- Each pull request must receive approval from at least one other team member before merging.
- Unresolved blocking review comments must be addressed before merging.
- Relevant acceptance criteria must be verified before integration.
- Changes must be linked to corresponding GitHub Issues.

## 4. Commit Naming Convention

The team uses descriptive commit messages with references to relevant GitHub Issues.

Examples:

- `feat: implement automatic reconnection (#12)`
- `fix: prevent duplicate messages (#13)`
- `docs: update project charter (#14)`
- `test: verify message persistence (#15)`
- `refactor: improve connection service (#16)`

The issue numbers above are illustrative examples.

## 5. Pull Request Workflow

1. Create or select a GitHub Issue.
2. Assign the issue to a responsible team member.
3. Create a dedicated development branch.
4. Implement the required changes.
5. Run relevant tests and verify acceptance criteria.
6. Create a pull request referencing the corresponding issue.
7. Request a review from another team member.
8. Resolve review comments and obtain approval.
9. Merge the approved pull request.
10. Update the task board and close the issue when its acceptance criteria are satisfied.

## 6. Quality Assurance

Before merging code changes, the responsible developer and reviewer must verify:

- Relevant acceptance criteria are satisfied.
- No known blocking defects remain.
- Existing core functionality is not broken.
- Relevant automated or manual tests have been completed.
- No credentials or sensitive information are included.
- Documentation is updated when necessary.

For Flutter code changes, the following commands should be executed where applicable:

- `flutter analyze`
- `flutter test`
- `flutter build apk --debug`

Physical Android device testing is required for changes affecting Bluetooth connectivity and multi-hop communication.

## 7. Task Board Governance

The team maintains a shared GitHub Projects board.

The proposed workflow includes:

- Charter & Setup
- To Do
- In Progress
- Review / QA
- Done

Each team member should have no more than two active tasks in progress simultaneously.

Tasks must include an assignee, priority, acceptance criteria, relevant MVP reference, CLO tag, and due date.

## 8. Compliance Verification

Compliance with the manual governance policy will be verified through:

- GitHub commit history.
- Pull request history.
- Peer review and approval records.
- Issue references.
- Task board activity.
- Testing evidence.
- Periodic repository audits.

Any violation of the governance policy must be documented and discussed by the team.

## 9. Limitations and Future Improvements

The current manual governance model depends on team compliance and does not technically prevent unauthorized direct pushes or unreviewed merges.

Automated branch protection may be introduced in the future if an appropriate GitHub plan becomes available without compromising repository confidentiality.

Acceptance of manual governance as an alternative for the competition track remains subject to instructor approval.

## 10. Related Documents

- [Project Charter](CHARTER.md)
- [Agreed MVP](MVP.md)
- [Prior-Work Snapshot](PRIOR_WORK.md)
- [Individual Responsibilities](RESPONSIBILITIES.md)