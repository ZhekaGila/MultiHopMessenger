# Project Charter

**Project Title:** Opportunistic Multi-Hop Messaging System for Android Smartphones

**Project Type:** Capstone Research and Development Project

**Competition Track:** Track B - Engineering Governance & Zero-Defect Challenge

**Date:** December 14, 2026

## 1. Problem Statement

Most modern messaging applications depend on an active internet connection to exchange messages. In areas with limited network coverage, during network outages, or in situations where internet access is unavailable, users may lose the ability to communicate.

Traditional direct Bluetooth communication is limited by the distance between connected devices. This restricts communication between users who are outside each other's direct Bluetooth range.

The proposed project addresses this limitation by developing an Android messaging application that uses Bluetooth Classic and opportunistic multi-hop message forwarding. Intermediate devices can store and forward messages, enabling communication between devices that do not have a direct connection.

## 2. Stakeholders

| Stakeholder | Role / Interest | Influence | Engagement Strategy |
|---|---|---|---|
| Course Instructor | Evaluates project planning, development governance, and assignment deliverables | High | Progress demonstrations and documentation reviews |
| Capstone Supervisor | Provides academic and technical guidance | High | Regular consultations and prototype demonstrations |
| Development Team | Designs, implements, tests, and maintains the application | High | Team meetings, GitHub Issues, and code reviews |
| Target End Users | Require communication when internet access is unavailable | Medium | User feedback and usability testing |
| Capstone Evaluation Committee | Evaluates technical implementation and research outcomes | High | Final demonstration and project defense |

## 3. Objectives

### Academic Objectives

- Demonstrate project initiation, planning, and MVP definition aligned with CLO1.
- Establish a structured collaborative development workflow aligned with CLO3.
- Investigate the feasibility of opportunistic multi-hop communication using Android smartphones.
- Evaluate the reliability and limitations of Bluetooth-based message forwarding.

### Product Objectives

- Enable offline text messaging between Android smartphones.
- Support simultaneous Bluetooth connections with multiple devices.
- Implement store-and-forward message delivery through intermediate devices.
- Provide end-to-end encryption and message delivery receipts.
- Ensure persistent local storage of messages and conversations.
- Improve usability through automatic device connection and reconnection.

### Engineering Governance Objectives

- Establish a structured GitHub repository and task management board.
- Maintain traceability between project requirements, issues, commits, and pull requests.
- Introduce peer code reviews and quality assurance procedures.
- Ensure transparent individual contributions throughout the development process.

## 4. Project Scope

### 4.1. In-Scope

- Android mobile application developed using Flutter and Kotlin.
- Bluetooth Classic device discovery and connectivity.
- Simultaneous connections with multiple Android devices.
- Offline text messaging.
- Opportunistic multi-hop message forwarding.
- Store-and-forward message delivery.
- Local SQLite database and message persistence.
- End-to-end message encryption.
- Message delivery receipts and duplicate prevention.
- Automatic device connection and reconnection.
- Basic chat and connection management interface.
- Functional, integration, and regression testing.
- GitHub repository, project documentation, and task board management.

### 4.2. Out-of-Scope

- Native iOS application.
- Voice and video calls.
- Multimedia and large file transfers.
- Integration with third-party messaging platforms.
- Cloud-based message synchronization.
- Internet-based message delivery.
- Large-scale commercial deployment.
- Alternative wireless communication technologies in the initial MVP.

These features are excluded from the initial release to reduce development complexity and maintain focus on the core research objective: reliable offline multi-hop text communication.

## 5. Success Criteria

| ID | Success Criterion | Verification Method |
|---|---|---|
| SC-01 | Two Android devices can establish a Bluetooth connection and exchange text messages without internet access | Functional demonstration |
| SC-02 | A message can be delivered from device A to device C through intermediate device B without a direct connection between A and C | Three-device integration test |
| SC-03 | Undelivered messages remain stored locally and can be forwarded when a suitable connection becomes available | Store-and-forward test |
| SC-04 | Messages and conversations remain available after restarting the application | Database persistence test |
| SC-05 | Previously known devices can automatically reconnect under supported connection conditions | Reconnection test |
| SC-06 | Encrypted message content cannot be read by an intermediate forwarding device | Encryption and forwarding test |
| SC-07 | The sender receives a delivery receipt after successful message delivery | End-to-end delivery test |
| SC-08 | All Must-Have MVP features pass their acceptance tests without unresolved blocking defects | MVP verification checklist |
| SC-09 | New development changes are traceable through GitHub Issues, commits, and reviewed pull requests | Repository and task board audit |
| SC-10 | Every team member demonstrates at least one meaningful and verifiable project contribution | Individual contribution review |
| SC-11 | The Project Charter and Agreed MVP are approved by the development team | Team approval record |

The project will be considered successful when the agreed MVP satisfies its functional acceptance criteria and the team provides verifiable evidence of structured collaborative development.