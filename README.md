# MultiHopMessenger

**Development and Evaluation of a Multi-Hop Messaging System for Android Smartphones under Intermittent Network Connectivity**

**Software Engineering | SE-2421 | First Pre-Defense - 24 October 2026**

MultiHopMessenger is a research-oriented Android messaging prototype exploring communication between nearby smartphones without an Internet connection. The project investigates **opportunistic store-and-forward messaging**: a device may keep a message locally and pass it to another device when a suitable connection becomes available.

The current repository contains an **early Flutter/Android implementation** with Bluetooth Classic communication, local message storage, and preliminary relay-handling logic. A complete multi-hop routing evaluation has **not yet been demonstrated**.

## 1. Problem and motivation

Conventional Internet-based messaging depends on network availability. In locations with weak coverage or during temporary outages, a continuous path between two smartphones may not exist. Opportunistic networking offers a way to investigate delayed delivery using intermittent device-to-device contacts.

Potential users include Android smartphone owners who experience connectivity interruptions, such as students, travelers, and people in areas with limited network coverage. The prototype is intended for **research and controlled testing**, not as a production messenger, emergency communication guarantee, or replacement for SMS.

## 2. Research focus

**Research question:**

- How do forwarding strategy (Epidemic versus Binary Spray-and-Wait) and controlled disconnection duration affect message delivery ratio, creation-to-delivery latency, and forwarding overhead in a small indoor Android smartphone network?

**Aim:** Evaluate the delivery reliability, waiting-inclusive latency, and forwarding cost of Epidemic and Binary Spray-and-Wait under controlled disconnection durations on compatible Android smartphones.

**Objectives:**

1. Define repeatable phone configurations, message workloads, contact schedules, message lifetime rules, and event-log formats.
2. Compare message delivery ratio under both forwarding strategies and planned disconnections.
3. Analyze creation-to-delivery latency and the time required to deliver queued messages after renewed contact.
4. Measure forwarding overhead and interpret the trade-offs between delivery, latency, and transmission cost.

## 3. Team and supervision

| **Team member** | **Responsibility** |
| --- | --- |
| **Zaman Baldauren Abylkanqyzy** | Android application interface, user interactions, and mobile application integration |
| **Gilazhev Zhandos Zhasulanuly** | Device-to-device communication, Bluetooth integration, forwarding and routing logic |
| **Abdraiym Zhaniya Maratkyzy** | Research design, user-needs evidence, testing procedures, data collection, and analysis |

**Supervisor:** Kutpanova Zarina Almabekovna  
**Educational program:** Software Engineering  
**Group:** SE-2421

Each team member is expected to contribute using an individual GitHub account and to link substantial work to the relevant task in YouTrack.

## 4. Technology stack

| **Component** | **Technology** | **Current use** |
| --- | --- | --- |
| Android user interface | **Flutter / Dart** | Screens, chat interactions, device and connection controls |
| Native Android communication | **Kotlin / Android Bluetooth API** | Bluetooth Classic RFCOMM server/client connections |
| Flutter-Android integration | **MethodChannel / EventChannel** | Native commands and asynchronous status/message events |
| Local message persistence | **SQLite (sqflite)** | Message records, status, and hop count |
| Message identity | **UUID (uuid)** | Unique message IDs |
| Device identity | **shared_preferences** | Locally persisted device UUID |
| Source control and work tracking | **GitHub / YouTrack** | Repository history and assigned tasks |

The current Bluetooth interface lists **previously paired devices**; automatic discovery of unpaired nearby phones is not established by this code snapshot.

## 5. Implementation status

The following distinction is important for the first pre-defense: **implemented in source code** does not automatically mean **validated on all target phones**.

| **Feature** | **Status** | **Evidence / limitation** |
| --- | --- | --- |
| Flutter Android interface | **Implemented in code** | lib/main.dart |
| Bluetooth permission requests and connection controls | **Implemented in code** | Native Kotlin activity and Android manifest |
| Bluetooth Classic RFCOMM server/client and text transfer | **Implemented in code** | android/app/src/main/kotlin/com/example/multihop_messenger/MainActivity.kt |
| Display previously paired Bluetooth devices | **Implemented in code** | Paired-device list exposed to Flutter |
| Local device UUID and message UUID | **Implemented in code** | device_identity.dart, message.dart |
| SQLite message records | **Implemented in code** | database_helper.dart |
| Preliminary relay-message storage, duplicate-ID handling, hop-count limit | **Partially implemented** | Message insertion and forwarding handlers in lib/main.dart |
| Persistent offline queue and message retries | **Implemented in code; device-level validation required** | Exponential backoff, retry state in SQLite, and 24-hour message TTL |
| General multi-hop forwarding through arbitrary available relays | **Not yet verified / incomplete** | Current forwarding is primarily destination-ID driven |
| Epidemic forwarding | **Implemented in source; device validation required** | Select in Devices; per-peer transfers stored in SQLite |
| Binary Spray-and-Wait forwarding | **Implemented in source; device validation required** | 8 initial tokens, persisted per-peer grants |
| Message status updates | **Implemented in code; device-level validation required** | Hop ACK sets `forwarded`; authenticated end-recipient receipts set `delivered` / `read`; expired and failed states are surfaced |
| Structured experimental event logs and metric export | **Planned** | Needed for reproducible evaluation |
| End-to-end message encryption | **Implemented in source code; device-level validation still required** | X25519 + HKDF-SHA256 + AES-256-GCM; relays forward ciphertext and cannot decrypt message bodies |

The development team has reported preliminary Bluetooth connectivity success. The source-code review alone does **not** establish repeatable end-to-end or multi-hop performance measurements.

### E2EE message flow

New messages use X25519 shared-secret derivation, HKDF-SHA256, and AES-256-GCM. Before sending or decrypting E2EE messages, users must compare peer fingerprints over a trusted channel and confirm them from the conversation security control on both devices. The AES-GCM AAD binds the ciphertext to the protocol version, message ID, sender ID, receiver ID, and UTC creation time. Relays may update `hopCount`; it is intentionally outside the authenticated metadata. Receivers continue to accept previous E2EE v1 payloads (without AAD). Previously queued legacy demo-key messages are re-encrypted from the sender's local plaintext after the peer key is verified; undeliverable legacy relay copies are marked failed. Incoming legacy packets are rejected because the demo key has been removed. Unknown encryption versions and failed authentication are rejected before saving a received message or creating its delivery receipt.

Delivery and read receipts use an end-to-end HMAC derived separately from the peer message key. Relays preserve and forward the signed receipt; the original sender verifies it before changing status to `delivered` or `read`. Hop ACKs and receipt ACKs use a separate HMAC key for each verified adjacent peer; a hop ACK only changes status to `forwarded`. Devices must verify fingerprints for peers whose hop ACKs they exchange. Pending messages retry with exponential backoff and expire after 24 hours. Local legacy messages remain readable; queued outgoing demo-key messages are re-encrypted after peer verification, while old in-flight demo-key packets are rejected.

## 6. Repository structure

The main project files are organized like this:

```text
MultiHopMessenger/
    android/
        app/
            src/
                main/
                    AndroidManifest.xml
                    kotlin/
                        com/example/multihop_messenger/
                            MainActivity.kt

    lib/
        database/
            database_helper.dart
        models/
            message.dart
        services/
            device_identity.dart
        main.dart

    pubspec.yaml
    pubspec.lock
    analysis_options.yaml
    .gitignore
    README.md
```

Most of the Flutter app is in `lib/`. The Bluetooth connection code is in `MainActivity.kt` under `android/`. We use `pubspec.yaml` for dependencies.

The research documents, diagrams, and prototype screenshots will be added to the repository after they are finalized.

## 7. Setup and run

### Prerequisites

- Flutter SDK supporting the Dart SDK constraint in [`pubspec.yaml`](pubspec.yaml) (^3.13.5).
- Android Studio or another configured Android SDK environment.
- Two **physical Android smartphones** with Bluetooth Classic support.
- Bluetooth enabled and the two phones paired through Android settings before connecting inside the app.
- Permission to use the devices for testing.

This is an **Android-focused prototype**; Bluetooth Classic functionality relies on the native Android implementation. An emulator alone is not an adequate test of device-to-device radio behavior.

### Run the app

Clone the repository:

```bash
git clone https://github.com/ZhekaGila/MultiHopMessenger.git
cd MultiHopMessenger
```

Install dependencies, check connected devices, and launch:

```bash
flutter pub get
flutter devices
flutter run
```

To install on two phones, repeat `flutter run` with the appropriate device ID (obtain IDs using `flutter devices`):

```bash
flutter run -d <android-device-id>
```

If the build environment does not satisfy the Dart SDK constraint, install a compatible Flutter release rather than changing dependency versions without review.

### Basic direct-message walkthrough

1. Install and open MultiHopMessenger on both Android phones, enable Bluetooth, and pair the phones in **Android Settings**.
2. In the app, select **Request Bluetooth Permission** where required and **Check Bluetooth**.
3. On the receiving phone, tap **Start Server**.
4. On the sending phone, tap **Show Paired Devices** and select the receiving phone to establish a connection.
5. Confirm that both apps show a connection status and exchange device UUIDs.
6. For direct delivery, use the peer's UUID as the destination (or leave the destination field empty, where supported by the current UI).
7. Enter a **single-line** synthetic text message and send it. Observe the message display and local storage behavior.
8. Tap **Disconnect** when finished.

**Current constraints:** Only one active RFCOMM connection is managed at a time in the native component; unpaired-device scanning is not implemented through the visible UI. The current send action also requires an active connection. These conditions limit the scenarios that can already be demonstrated.

## 8. Testing and evaluation plan

The intended evaluation uses **three to five compatible Android devices**, a consistent app build, and controlled contact schedules.

| **Scenario** | **Purpose** | **Evidence to collect** |
| --- | --- | --- |
| S0 - Direct connection | Establish a one-hop communication baseline | Send/receive IDs and connection events |
| S1 - Relay / multi-hop | Test delivery through at least one intermediate device | Per-hop message events and final receipt |
| S2 - Short interruption | Test storage and forwarding after a shorter planned outage | Queue events, reconnection, delivery outcome |
| S3 - Longer interruption | Compare delivery behavior under a longer outage | Delivery ratio, waiting-inclusive latency, forwarding cost |

Planned primary measures:

- **Message Delivery Ratio (MDR)** = delivered unique message IDs / generated unique message IDs × 100%.
- **Creation-to-delivery latency** = destination receipt time - source creation time, for delivered messages; device-clock consistency must be checked.
- **Forwarding overhead** = counted device-to-device transmission attempts / successfully delivered messages, with retransmission counting defined in the experiment protocol.
- **Hop count** = number of wireless transfers on the successful delivery path.

**Experimental results are not included in this README.** The final policy comparison requires device validation of Epidemic and Binary Spray-and-Wait, repeatable conditions, and anonymized event logs.

### Existing checks

```bash
flutter analyze
```

Unit/integration tests for routing policies, persistence, and measured delivery should be added as the prototype matures. The uploaded source snapshot does not include a verified automated test suite.

## 9. User research and privacy

An initial anonymous Google Forms questionnaire received **seven responses** from students reported to be at Astana IT University. Preliminary findings identified interest in connectivity-independent messaging, fast delivery, visible delivery status, and privacy-aware design. The sample is small and is **not representative** of all students or Android users.

- Use synthetic test text rather than personal conversations.
- Obtain consent from device owners before experiments.
- Avoid collecting contact lists or unnecessary personal identifiers.
- Anonymize device IDs and export files used for research.
- Do not claim end-to-end encryption unless it is implemented and verified.

## 10. Project management and milestones

Project tasks, responsibilities, and acceptance criteria are tracked in YouTrack. One existing task is:

- [MHM-14 - Conduct Real-Device Multi-Hop Routing Experiments](https://zhandos.youtrack.cloud/issue/MHM-14/Conduct-Real-Device-Multi-Hop-Routing-Experiments)

Planned milestones:

1. **Research and design:** proposal, user evidence, scientific literature, comparisons, requirements, and architecture.
2. **Direct communication:** validate Bluetooth connectivity and short-text transfer on physical phones.
3. **Multi-hop implementation:** strengthen persistent store-and-forward behavior and implement both forwarding policies.
4. **Experimental evaluation:** controlled outages, logging, metric calculations, and comparison of policies.
5. **Final documentation and defense:** reproducible results, limitations, conclusions, and presentation.

Individual contributions should be visible through identifiable commits and linked tasks. Supervisor comments and corresponding revisions should be recorded only after actual review.

## 11. Known limitations and next steps

- Confirm the Bluetooth transport on each intended Android model and Android version.
- Test queue survival across interruptions and application restarts.
- Verify relay behavior with at least three real phones and rule out unintended direct connectivity.
- Implement and validate **Epidemic** and **Binary Spray-and-Wait** as distinct routing strategies.
- Define and implement delivery acknowledgments, TTL handling, duplicate suppression, and bounded retries.
- Add exportable event logs and repeatable analysis scripts.
- Add automated tests and complete pre-defense documentation and traceability.

## 12. Project links

- **Repository:** [https://github.com/ZhekaGila/MultiHopMessenger](https://github.com/ZhekaGila/MultiHopMessenger)
- **YouTrack:** https://zhandos.youtrack.cloud/issues/MHM
- **Project report and supporting documentation:** (https://docs.google.com/document/d/1gBlsgaA1NJ5KkB4WXQNb5HB0dLYVCp56/edit?usp=drive_link&ouid=100738354704833960248&rtpof=true&sd=true)

---

**Academic research prototype - work in progress.** All feature claims and performance conclusions should be supported by source code, reproducible demonstrations, and experimental evidence.

### Forwarding experiments and storage cleanup

On the Devices tab, select Direct route, Epidemic, or Binary Spray-and-Wait
before creating a message. The choice is stored per message and propagated to
relays. Binary Spray-and-Wait starts with 8 copies, splits the remaining
tokens between peers, and sends directly to the destination when only one
token remains. Epidemic attempts each connected peer once per message, with
retries until its authenticated hop ACK arrives. Adjacent peers must have
verified keys for research forwarding. All participating devices should run
the same build.

The 24-hour lifetime is based on creation time. Hourly cleanup removes expired
relay copies and their transfer records, and removes logs and receipts older
than seven days. Local conversation history is retained. Token reservations
are persisted before transmission and reused on retry. If a peer never
acknowledges, reserved tokens can remain unavailable to other peers.

These policies are intended for controlled experiments with trusted relays.
Forwarding policy and token metadata are not authenticated by the message
encryption. Delivery receipts still use the existing route-based forwarding
mechanism. Validate multi-device contacts, restarts and receipt delivery on
physical phones before reporting experimental results.

### Optional online mailbox

The Android app can send direct encrypted messages over an HTTPS mailbox.
The self-hosted server stores ciphertext and delivery/read receipts in SQLite.
It requires Python 3.9 or newer and an HTTPS reverse proxy with a trusted
certificate. This is a research server and has no production abuse protection,
account recovery, push notifications, or background delivery when the app is
closed.

Start the server on a machine you control:

```bash
python3 server/online_server.py --host 127.0.0.1 --port 8080 --database mailbox.sqlite3
```

Configure your HTTPS reverse proxy to forward requests to port 8080. Do not
expose the Python HTTP listener directly to the Internet. For each phone,
open **Devices → Online mailbox → Settings** and enter the same HTTPS origin.
Both phones must connect once to register. Copy each device UUID from
**This device**, then use **New online chat** on each phone to look up the
other UUID. Compare the fingerprints over a trusted channel and confirm on
both phones. Direct messages then queue locally and synchronize while the app
is open. The server does not receive plaintext message bodies. It can see
device IDs, public keys, timestamps and traffic metadata.

The online channel is used for Direct route messages only. Epidemic and
Binary Spray-and-Wait remain Bluetooth experiments. Keep the server database
private and back it up as appropriate. Losing the device's secure storage
requires a new identity or operator intervention for the server registration.

### Persistent internet deployment

A VPS deployment with Docker Compose, Caddy HTTPS, persistent SQLite storage
and a registration key is provided in [deploy/README.md](deploy/README.md).
It requires a VPS and a public DNS name. The app supports the registration key
in **Devices → Online mailbox → Settings**. The service is not deployed by
committing these files.
