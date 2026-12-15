# Individual Responsibilities and Team Governance

**Project Title:** Opportunistic Multi-Hop Messaging System for Android Smartphones

**Competition Track:** Track B - Engineering Governance & Zero-Defect Challenge

**Team Size:** 3 members

**Date:** December 14, 2026

## 1. Team Structure and Responsibilities

| Team Member | Primary Role | Responsibilities | Key Deliverables | CLO |
|---|---|---|---|---|
| Zhandos Gilazhev | Core Developer / Networking & Backend | Bluetooth connectivity, multi-hop routing, database functionality, encryption, message reliability, and application architecture | Networking components, database services, automatic connection mechanism, technical implementation | CLO1, CLO3 |
| Baldauren Zaman | Frontend / UI Developer | User interface development, usability improvements, connection management interface, and integration with application logic | Chat interface, connection screens, UI components, and visual improvements | CLO3 |
| Zhaniya Abdraiym | Documentation & Academic Coordination | Project documentation, academic requirements, research materials, submission preparation, and defense preparation | Academic reports, project documentation, research materials, and submission evidence | CLO1, CLO3 |

## 2. Shared Responsibilities

Although each team member has a primary area of responsibility, the team follows a flexible collaboration model.

Shared responsibilities include:

- Functional and integration testing.
- Identification and resolution of software defects.
- Peer code reviews and pull request verification.
- Project planning and MVP scope discussions.
- Updating GitHub Issues and task board statuses.
- Reviewing project documentation.
- Preparing project demonstrations and defense materials.
- Supporting other team members when necessary.

Primary roles define ownership but do not restrict individual contributions to other project areas.

## 3. RACI Matrix

The RACI matrix defines responsibility and accountability for the main project activities.

- **R - Responsible:** Performs the work.
- **A - Accountable:** Owns the outcome and ensures completion.
- **C - Consulted:** Provides feedback or technical assistance.
- **I - Informed:** Receives progress updates.
- **A/R:** Both accountable and responsible.

| Activity | Zhandos Gilazhev | Baldauren Zaman | Zhaniya Abdraiym |
|---|---|---|---|
| Project Charter | C | C | A/R |
| MVP definition and scope management | A/R | C | C |
| Application architecture | A/R | C | I |
| Bluetooth connectivity | A/R | C | I |
| Multi-hop routing | A/R | C | I |
| Database functionality | A/R | C | I |
| End-to-end encryption | A/R | C | I |
| Automatic connection and reconnection | A/R | C | I |
| User interface development | C | A/R | C |
| UI and application logic integration | R | A/R | I |
| User experience improvements | C | A/R | C |
| Functional and integration testing | A/R | R | R |
| Bug fixing | A/R | R | R |
| Repository and task board governance | A/R | R | R |
| Academic documentation | C | C | A/R |
| Research documentation | R | C | A/R |
| Submission evidence preparation | R | R | A/R |
| Project demonstration and defense | A/R | R | R |

## 4. Flexible Task Ownership and Handoff Policy

The team follows a flexible task allocation approach to maintain development continuity when individual members have limited availability.

If a team member is temporarily unavailable or unable to complete an assigned task within the planned period, other team members may temporarily assume responsibility for that task.

The proposed handoff procedure is:

1. Identify the affected tasks and their current implementation status.
2. Communicate relevant requirements, technical details, and existing blockers.
3. Reassign the corresponding GitHub Issues to available team members.
4. Continue development using dedicated feature branches.
5. Submit changes through pull requests and peer review.
6. Update the task board and document the completed contributions.
7. Inform the original task owner about completed changes and remaining work.

Temporary reassignment does not permanently change the primary responsibilities of team members.

## 5. Current Iteration Handoff Example

During December 14–15, 2026, Zhandos Gilazhev has limited availability for secondary development tasks and will primarily focus on implementing automatic Bluetooth connection functionality.

To maintain project progress, Baldauren Zaman and Zhaniya Abdraiym will support development by taking responsibility for selected smaller tasks, including:

- Fixing minor application defects.
- Adding diagnostic logs to the application interface.
- Supporting verification of the implemented changes.

Specific task ownership will be recorded through GitHub Issues and the project task board.

This arrangement allows the team to continue parallel development without interrupting the implementation of core networking functionality.

## 6. Development Governance

All team members are expected to follow the following development rules:

- Work on assigned GitHub Issues.
- Use dedicated feature or documentation branches.
- Avoid direct pushes to the main branch.
- Reference relevant issue IDs in commits and pull requests.
- Submit changes through pull requests.
- Obtain approval from at least one other team member before merging.
- Verify acceptance criteria before moving tasks to Done.
- Keep the task board updated.
- Communicate blockers and availability limitations.

## 7. Individual Contribution Evidence

Individual contributions will be verified using:

| Evidence | Verification Purpose |
|---|---|
| GitHub commits | Identifies individual code and documentation contributions |
| GitHub Issues | Demonstrates task ownership and completion |
| Pull requests | Demonstrates implementation and integration activities |
| Code reviews | Demonstrates peer verification and collaboration |
| Task board history | Demonstrates task progress and reassignment |
| Documentation changes | Demonstrates academic and organizational contributions |
| Testing records | Demonstrates quality assurance activities |

Contributions are evaluated based on their relevance, quality, and verifiable outcomes rather than the number of commits alone.

## 8. Team Approval

The responsibility allocation and collaboration model are based on the team's existing working arrangements.

The detailed RACI matrix and development governance procedures are subject to team review and approval.

| Team Member | Approval Status |
|---|---|
| Zhandos Gilazhev | Pending |
| Baldauren Zaman | Pending |
| Zhaniya Abdraiym | Pending |

## 9. Related Documents

- [Project Charter](CHARTER.md)
- [Agreed MVP](MVP.md)
- [Prior-Work Snapshot](PRIOR_WORK.md)

## 10. Additional Technical and Repository Responsibilities

In addition to her primary role in Documentation and Academic Coordination, Zhaniya Abdraiym undertook selected technical and repository-related responsibilities during the current project iteration.

These additional contributions supported application logic, diagnostic capabilities, testing, and development traceability.

### Additional Technical Contributions

| Task | Responsibilities | Evidence |
|---|---|---|
| Message Delivery Status Indicators (Issue #8) | Implemented a reusable message status indicator component, integrated it into the conversation interface, and added corresponding unit tests. | Commit `a9d977a`; branch `feature/message-status-indicators`; files `lib/widgets/message_status_indicator.dart`, `lib/widgets/conversation_tab.dart`, `lib/main.dart`, and `test/message_status_indicator_test.dart`. |
| Encryption and Queue Diagnostic Logging (Issue #9) | Added diagnostic event types and logging-related functionality, integrated logging into the application and encryption service, and implemented a network logs screen with corresponding tests. | Commit `869e7e0`; branch `feature/diagnostic-logs`; files `lib/models/network_log.dart`, `lib/screens/network_logs_screen.dart`, `lib/screens/home_screen.dart`, `lib/services/end_to_end_encryption_service.dart`, `lib/database/database_helper.dart`, and `test/network_log_event_types_test.dart`. |

### Repository and Quality Assurance Responsibilities

Additional responsibilities included:

- Working with dedicated Git feature branches linked to development tasks.
- Maintaining traceability between implementation commits and GitHub Issues.
- Supporting the pull request-based integration workflow.
- Verifying implemented functionality through automated Flutter tests.
- Supporting project documentation and repository governance procedures.
- Providing implementation and testing evidence for individual contribution assessment.

### Responsibility Boundaries

These additional contributions complement, rather than replace, Zhaniya Abdraiym's primary responsibility for Documentation and Academic Coordination.

They do not transfer ownership of the core Bluetooth networking architecture, database architecture, or end-to-end encryption design from their designated primary owners.

The additional technical tasks demonstrate flexible team collaboration and contribution beyond the initially assigned primary role.

### Verification of Contributions

The contributions described above are traceable through the corresponding Git branches, commits, source files, and automated tests.

Both feature branches have been integrated into the current `main` branch. Their commits are reachable from `origin/main`.