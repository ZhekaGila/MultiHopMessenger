# Prior-Work Snapshot

## 1. Project Information

- **Project Title:** Opportunistic Multi-Hop Messaging System for Android Smartphones
- **Snapshot Date:** 2026-12-14
- **Repository:** [https://github.com/ZhekaGila/MultiHopMessenger](https://github.com/ZhekaGila/MultiHopMessenger)
- **Baseline Branch:** `e2ee-metadata-aad`
- **Remote Tracking Branch:** `origin/e2ee-metadata-aad`
- **Baseline Commit:** `91249352d6ffc7ed6e244bb157d586c97b52df36`
- **Commit Description:** Complete E2EE receipts and message reliability
- **Working Tree Status:** Clean
- **Estimated MVP Completion:** 40%

## 2. Project Background

The project is an ongoing capstone research and development project focused on enabling offline communication between Android smartphones using Bluetooth and opportunistic multi-hop message forwarding.

Before the current iteration, the team established the application architecture, implemented basic communication functionality, and developed several networking and security components.

## 3. Technology Stack

| Technology        | Purpose                                  |
| ----------------- | ---------------------------------------- |
| Flutter / Dart    | Application interface and business logic |
| Kotlin            | Native Android Bluetooth functionality   |
| Bluetooth Classic | Device-to-device communication           |
| SQLite            | Local data persistence                   |
| Git / GitHub      | Version control and collaboration        |
| X25519            | Shared secret derivation                 |
| HKDF-SHA256       | Cryptographic key derivation             |
| AES-256           | Message encryption                       |

## 4. Existing Work

| Component                      | Baseline Status                                       |
| ------------------------------ | ----------------------------------------------------- |
| Application user interface     | Basic interface implemented                           |
| Bluetooth connectivity         | Basic functionality implemented                       |
| Multiple Bluetooth connections | Initial implementation available                      |
| Text messaging                 | Basic functionality operational                       |
| Multi-hop message forwarding   | Initial implementation available                      |
| End-to-end encryption          | Implementation available; further validation required |
| Message delivery receipts      | Implementation available; further validation required |
| Local database                 | Partially implemented                                 |
| Automatic device connection    | Pending further development                           |
| Comprehensive system testing   | In progress                                           |

## 5. Repository History and Evidence

The following commits demonstrate development completed before the current iteration:

| Commit    | Description                                         |
| --------- | --------------------------------------------------- |
| `9124935` | Complete E2EE receipts and message reliability      |
| `53046af` | Add authenticated E2EE message metadata             |
| `8a12d10` | Merge pull request #4 - End-to-end encryption       |
| `fa6f799` | Merge pull request #3 - Message receipts            |
| `066a368` | Integrate end-to-end encryption into message flow   |
| `f6a74a4` | Implement individual end-to-end message encryption  |
| `f0f20ec` | Derive directional AES-256 keys using HKDF-SHA256   |
| `30eb520` | Implement X25519 shared secret derivation and tests |
| `0cb3559` | Propagate public keys across the multi-hop network  |

## 6. Existing Development Workflow

The repository already contains several feature branches, including:

- `feature/bluetooth-multiconnection`
- `feature/end-to-end-encryption`
- `feature/network-logging`
- `feature/receipts`
- `refactor/split-main`
- `defense-testing`

The existing commit history demonstrates feature-based development and integration through pull requests.

## 7. Remaining Work

- Complete local database functionality.
- Implement automatic device connection and reconnection.
- Improve message delivery reliability.
- Validate multi-hop communication across multiple Android devices.
- Conduct integration and regression testing.
- Improve project documentation and development governance.

## 8. Initial Risks

| Risk                                             | Potential Impact                           |
| ------------------------------------------------ | ------------------------------------------ |
| Bluetooth compatibility across Android devices   | Connection failures on certain smartphones |
| Limited availability of physical testing devices | Insufficient multi-hop testing coverage    |
| Unstable device connections                      | Delayed or unsuccessful message delivery   |
| Incomplete database functionality                | Inconsistent message persistence           |
| Integration complexity                           | Regression defects during development      |

## 9. Baseline Declaration

All work documented in this snapshot represents the project state before the new assignment iteration. Existing implementations and commits will not be counted as newly completed work during the current iteration.

The baseline commit serves as a verifiable reference for evaluating subsequent development and individual contributions.
