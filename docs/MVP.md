# Agreed Minimum Viable Product (MVP)

**Project Title:** Opportunistic Multi-Hop Messaging System for Android Smartphones

**Competition Track:** Track B - Engineering Governance & Zero-Defect Challenge

**Date:** December 14, 2026

**Approval Status:** Pending team approval

## 1. MVP Goal

The goal of the MVP is to deliver a functional Android messaging application that enables secure offline text communication through direct Bluetooth connections and opportunistic multi-hop message forwarding.

The MVP focuses on validating the core communication architecture, message persistence, security, delivery reliability, and connection management rather than providing a feature-rich commercial messaging application.

## 2. Prioritization Method

The MoSCoW prioritization method is used to define the scope of the initial release:

- **Must Have:** Essential functionality required for successful MVP delivery.
- **Should Have:** Important improvements that do not prevent core MVP operation.
- **Could Have:** Optional improvements implemented if sufficient resources are available.
- **Won't Have:** Features excluded from the current release.

## 3. Must-Have Features

| ID | Feature | Definition of Done | Charter Reference |
|---|---|---|---|
| MVP-01 | Bluetooth device discovery and connection | Two supported Android devices can discover and establish a Bluetooth connection without internet access. | SC-01 |
| MVP-02 | Direct text messaging | Connected devices can exchange and display text messages without internet access. | SC-01 |
| MVP-03 | Multiple Bluetooth connections | An intermediate Android device can maintain simultaneous connections with at least two other devices. | SC-02 |
| MVP-04 | Multi-hop message forwarding | Device A can deliver a message to device C through device B without a direct connection between A and C. | SC-02 |
| MVP-05 | Store-and-forward mechanism | An undelivered message is stored locally and forwarded when a suitable connection becomes available. | SC-03 |
| MVP-06 | Local database and chat persistence | Messages and conversations remain accessible after restarting the application. | SC-04 |
| MVP-07 | Automatic connection and reconnection | Previously known and authorized devices can automatically reconnect when available under supported operating conditions. | SC-05 |
| MVP-08 | End-to-end encryption | The intended recipient can decrypt a message, while an intermediate forwarding device cannot access its plaintext content. | SC-06 |
| MVP-09 | Message delivery receipts | The sender receives a delivery confirmation after the intended recipient successfully receives the message. | SC-07 |
| MVP-10 | Duplicate message prevention | Repeated reception of the same message does not create duplicate chat entries or uncontrolled forwarding loops. | SC-08 |
| MVP-11 | Basic user interface | Users can manage connections, access conversations, send messages, and view delivery statuses. | SC-01, SC-07, SC-08 |
| MVP-12 | Functional and integration testing | All Must-Have product features pass documented acceptance tests without unresolved blocking defects. | SC-08 |
| MVP-13 | Repository and development governance | Project documentation, task board, linked issues, commits, and reviewed pull requests are available for verification. | SC-09, SC-10, SC-11 |

## 4. Should-Have Features

| ID | Feature | Definition of Done |
|---|---|---|
| MVP-14 | Enhanced connection management | The application provides understandable connection states and handles common connection failures gracefully. |
| MVP-15 | Network diagnostics | Developers can inspect connection events, message forwarding, and delivery-related logs. |
| MVP-16 | Extended device compatibility | The application is tested across multiple Android smartphone manufacturers and supported Android versions. |
| MVP-17 | Public key verification interface | Users can inspect and compare public key fingerprints through an accessible interface. |

## 5. Could-Have Features

| ID | Feature | Definition of Done |
|---|---|---|
| MVP-18 | Network visualization | The application displays available peers and active device connections. |
| MVP-19 | Extended delivery statistics | Basic message delivery time, hop count, and delivery success statistics are available. |
| MVP-20 | Additional interface improvements | Non-essential usability and visual improvements are implemented without affecting core functionality. |

## 6. Won't-Have Features

| ID | Feature | Reason for Deferral |
|---|---|---|
| MVP-21 | Native iOS application | The research focuses on Android smartphones and Android Bluetooth capabilities. |
| MVP-22 | Voice and video calls | Real-time media transmission introduces additional bandwidth and latency requirements. |
| MVP-23 | Multimedia and large file transfers | The initial release prioritizes reliable text message delivery. |
| MVP-24 | Third-party messaging integration | External platform integration introduces additional dependencies and complexity. |
| MVP-25 | Cloud synchronization | The primary objective is communication without internet access. |
| MVP-26 | Internet-based message delivery | Internet connectivity is not required for the core research objective. |
| MVP-27 | Alternative wireless transport technologies | The initial implementation focuses on Bluetooth Classic. |

## 7. Baseline Implementation Status

The following table reflects the preliminary project state documented in PRIOR_WORK.md.

| MVP Reference | Component | Baseline Status |
|---|---|---|
| MVP-01 | Bluetooth connectivity | Basic implementation available |
| MVP-02 | Direct text messaging | Basic functionality operational |
| MVP-03 | Multiple connections | Initial implementation available |
| MVP-04 | Multi-hop forwarding | Initial implementation available |
| MVP-05 | Store-and-forward | Further development and validation required |
| MVP-06 | Local database | Partially implemented |
| MVP-07 | Automatic connection and reconnection | Pending further development |
| MVP-08 | End-to-end encryption | Implemented; further validation required |
| MVP-09 | Delivery receipts | Implemented; further validation required |
| MVP-10 | Duplicate prevention | Requires verification |
| MVP-11 | User interface | Basic implementation available |
| MVP-12 | Testing | In progress |
| MVP-13 | Development governance | Partially established |

The estimated overall MVP completion at the beginning of the iteration is approximately 40%. This estimate is preliminary and will be refined through acceptance testing and task board progress tracking.

## 8. MVP Acceptance Criteria

The MVP will be accepted when:

- All Must-Have features satisfy their Definitions of Done.
- Direct and multi-hop messaging scenarios are successfully demonstrated on physical Android devices.
- Message persistence, automatic reconnection, encryption, and delivery receipts are verified.
- No unresolved blocking defects remain in the core communication workflow.
- All new development tasks are traceable through GitHub Issues, commits, and reviewed pull requests.
- Every team member provides evidence of meaningful individual contributions.
- The team approves the final MVP scope and acceptance results.

## 9. Scope Change Management

Any proposed addition or modification to the agreed MVP must be documented as a GitHub Issue and evaluated according to its impact on development time, technical complexity, testing requirements, and project objectives.

Should-Have and Could-Have features must not delay the completion of Must-Have features.

Changes to the agreed MVP scope require team approval and corresponding updates to CHARTER.md, MVP.md, and the project task board.

## 10. Related Documents

- [Project Charter](CHARTER.md)
- [Prior-Work Snapshot](PRIOR_WORK.md)
