import 'package:uuid/uuid.dart';
import 'package:path/path.dart';
import 'package:sqflite/sqflite.dart';

import '../models/network_log.dart';
import '../models/message.dart';
import '../models/forwarding_policy.dart';
import '../models/receipt.dart';
import '../models/spray_transfer.dart';

enum SprayReceiveResult { accepted, duplicate, rejected }

class DatabaseHelper {
  DatabaseHelper._();

  static final DatabaseHelper instance = DatabaseHelper._();
  static Database? _database;

  Future<void> _upsertAuthenticatedReceipt(
    DatabaseExecutor executor,
    Receipt receipt, {
    required String status,
  }) async {
    if (!receipt.isAuthenticated) {
      throw StateError('Cannot persist an unauthenticated receipt');
    }

    final rows = await executor.query(
      'receipts',
      where: 'id = ?',
      whereArgs: [receipt.id],
      limit: 1,
    );

    if (rows.isEmpty) {
      await executor.insert('receipts', {
        ...receipt.toMap(),
        'status': status,
      }, conflictAlgorithm: ConflictAlgorithm.abort);
      return;
    }

    final existing = Receipt.fromMap(rows.first);
    if (!existing.isAuthenticated || existing.status == 'discarded') {
      await executor.update(
        'receipts',
        {...receipt.toMap(), 'status': status},
        where: 'id = ?',
        whereArgs: [receipt.id],
      );
      return;
    }

    if (existing.messageId != receipt.messageId ||
        existing.type != receipt.type ||
        existing.senderId != receipt.senderId ||
        existing.receiverId != receipt.receiverId ||
        existing.createdAt.toUtc() != receipt.createdAt.toUtc() ||
        existing.authVersion != receipt.authVersion ||
        existing.authMac != receipt.authMac) {
      throw StateError('Conflicting receipt ID: ${receipt.id}');
    }
  }

  static Future<void> _createNetworkLogsTable(Database db) async {
    await db.execute('''
      CREATE TABLE network_logs (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        timestamp TEXT NOT NULL,
        event_type TEXT NOT NULL,
        message_id TEXT,
        device_id TEXT NOT NULL,
        peer_id TEXT,
        hop_count INTEGER,
        details TEXT
      )
    ''');

    await db.execute('''
      CREATE INDEX idx_network_logs_timestamp
      ON network_logs(timestamp)
    ''');

    await db.execute('''
      CREATE INDEX idx_network_logs_message_id
      ON network_logs(message_id)
    ''');
  }

  static Future<void> _createReceiptsTable(Database db) async {
    await db.execute('''
      CREATE TABLE receipts (
        id TEXT PRIMARY KEY,
        message_id TEXT NOT NULL,
        type TEXT NOT NULL,
        sender_id TEXT NOT NULL,
        receiver_id TEXT NOT NULL,
        created_at TEXT NOT NULL,
        hop_count INTEGER NOT NULL DEFAULT 0,
        status TEXT NOT NULL DEFAULT 'pending',
        auth_version TEXT,
        auth_mac TEXT
      )
    ''');

    await db.execute('''
      CREATE INDEX idx_receipts_status
      ON receipts(status)
    ''');

    await db.execute('''
      CREATE INDEX idx_receipts_message_id
      ON receipts(message_id)
    ''');
  }

  static Future<void> _createDevicePublicKeysTable(Database db) async {
    await db.execute('''
      CREATE TABLE device_public_keys (
        device_id TEXT PRIMARY KEY,
        public_key TEXT NOT NULL,
        created_at TEXT NOT NULL,
        is_verified INTEGER NOT NULL DEFAULT 0
          CHECK (is_verified IN (0, 1)),
        verified_at TEXT
      )
    ''');
  }

  static Future<void> _createRoutingTables(Database db) async {
    await db.execute("""
      CREATE TABLE forwarding_transfers (
        message_id TEXT NOT NULL, peer_id TEXT NOT NULL,
        tokens INTEGER NOT NULL, attempts INTEGER NOT NULL,
        last_attempt_at TEXT NOT NULL, acknowledged INTEGER NOT NULL DEFAULT 0,
        PRIMARY KEY (message_id, peer_id)
      )
    """);
  }

  static Future<void> _createMessageTransfersTable(Database db) async {
    await db.execute('''
      CREATE TABLE message_transfers (
        message_id TEXT NOT NULL,
        peer_device_id TEXT NOT NULL,
        transfer_id TEXT NOT NULL UNIQUE,
        copies_transferred INTEGER NOT NULL
          CHECK (copies_transferred BETWEEN 1 AND 8),
        status TEXT NOT NULL DEFAULT 'reserved'
          CHECK (status IN ('reserved', 'confirmed')),
        created_at TEXT NOT NULL,
        confirmed_at TEXT,
        PRIMARY KEY (message_id, peer_device_id)
      )
    ''');

    await db.execute('''
      CREATE INDEX idx_message_transfers_status
      ON message_transfers(status)
    ''');
  }

  static Future<void> _createReceivedSprayTransfersTable(Database db) async {
    await db.execute('''
      CREATE TABLE received_spray_transfers (
        transfer_id TEXT PRIMARY KEY,
        message_id TEXT NOT NULL UNIQUE,
        sender_device_id TEXT NOT NULL,
        receiver_device_id TEXT NOT NULL,
        copies_transferred INTEGER NOT NULL
          CHECK (copies_transferred BETWEEN 1 AND 4),
        received_at TEXT NOT NULL
      )
    ''');
  }

  static Future<void> _createReceiptTransfersTable(Database db) async {
    await db.execute('''CREATE TABLE receipt_transfers (
        receipt_id TEXT NOT NULL,
        peer_device_id TEXT NOT NULL,
        attempts INTEGER NOT NULL DEFAULT 0,
        last_attempt_ms INTEGER NOT NULL,
        confirmed INTEGER NOT NULL DEFAULT 0 CHECK (confirmed IN (0, 1)),
        PRIMARY KEY (receipt_id, peer_device_id)
      )''');
  }

  Future<Database> get database async {
    if (_database != null) return _database!;

    final databasePath = await getDatabasesPath();
    final path = join(databasePath, 'multihop_messenger.db');

    _database = await openDatabase(
      path,
      version: 12,
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE messages (
            id TEXT PRIMARY KEY,
            sender_id TEXT NOT NULL,
            receiver_id TEXT NOT NULL,
            text TEXT NOT NULL,
            encrypted_payload TEXT,
            is_read INTEGER NOT NULL DEFAULT 1,
            created_at TEXT NOT NULL,
            status TEXT NOT NULL,
            hop_count INTEGER NOT NULL DEFAULT 0,
            retry_count INTEGER NOT NULL DEFAULT 0,
            last_attempt_at TEXT,
            expires_at TEXT NOT NULL,
            forwarding_policy TEXT NOT NULL DEFAULT 'direct',
            copy_tokens INTEGER NOT NULL DEFAULT 1,
            copies_remaining INTEGER NOT NULL DEFAULT 1
              CHECK (copies_remaining BETWEEN 0 AND 8)
          )
        ''');

        await db.execute('''
          CREATE INDEX idx_messages_created_at
          ON messages(created_at)
        ''');

        await db.execute('''
          CREATE INDEX idx_messages_status
          ON messages(status)
        ''');

        await _createNetworkLogsTable(db);
        await _createReceiptsTable(db);
        await _createDevicePublicKeysTable(db);
        await _createRoutingTables(db);
        await db.execute(
          'CREATE TABLE online_uploads (message_id TEXT PRIMARY KEY)',
        );
        await _createMessageTransfersTable(db);
        await _createReceivedSprayTransfersTable(db);
        await _createReceiptTransfersTable(db);
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        if (oldVersion < 2) {
          await _createNetworkLogsTable(db);
        }

        if (oldVersion < 3) {
          await db.execute('''
            ALTER TABLE messages
            ADD COLUMN encrypted_payload TEXT
          ''');
        }
        if (oldVersion < 4) {
          await db.execute('''
            ALTER TABLE messages
            ADD COLUMN is_read INTEGER NOT NULL DEFAULT 1
          ''');
        }
        if (oldVersion < 5) {
          await _createReceiptsTable(db);
        }
        if (oldVersion < 6) {
          await _createDevicePublicKeysTable(db);
        }
        if (oldVersion == 6) {
          await db.execute('''
            ALTER TABLE device_public_keys
            ADD COLUMN is_verified INTEGER NOT NULL DEFAULT 0
              CHECK (is_verified IN (0, 1))
          ''');

          await db.execute('''
            ALTER TABLE device_public_keys
            ADD COLUMN verified_at TEXT
          ''');
        }

        if (oldVersion < 8) {
          await db.execute('''
            ALTER TABLE messages
            ADD COLUMN retry_count INTEGER NOT NULL DEFAULT 0
          ''');
          await db.execute('''
            ALTER TABLE messages
            ADD COLUMN last_attempt_at TEXT
          ''');
          await db.execute('''
            ALTER TABLE messages
            ADD COLUMN expires_at TEXT
          ''');
          await db.execute('''
            UPDATE messages
            SET expires_at = strftime(
              '%Y-%m-%dT%H:%M:%fZ', created_at, '+24 hours'
            )
            WHERE expires_at IS NULL
          ''');
          await db.execute('''
            UPDATE messages
            SET status = 'pending', retry_count = 0, last_attempt_at = NULL
            WHERE status = 'forwarded'
          ''');

          if (oldVersion >= 5) {
            await db.execute('''
              ALTER TABLE receipts ADD COLUMN auth_version TEXT
            ''');
            await db.execute('''
              ALTER TABLE receipts ADD COLUMN auth_mac TEXT
            ''');
          }

          await db.execute('''
            UPDATE receipts
            SET status = 'discarded'
            WHERE status = 'pending' AND auth_mac IS NULL
          ''');
        }

        // Versions 9–11 were used by two divergent branches.
        final columns = (await db.rawQuery('PRAGMA table_info(messages)'))
            .map((row) => row['name'])
            .toSet();
        final hadCopies = columns.contains('copies_remaining');
        final hadPolicy = columns.contains('forwarding_policy');
        if (!hadPolicy) {
          await db.execute(
            "ALTER TABLE messages ADD COLUMN forwarding_policy TEXT NOT NULL DEFAULT 'direct'",
          );
          if (hadCopies) {
            await db.execute(
              "UPDATE messages SET forwarding_policy = 'binarySprayAndWait'",
            );
          }
        }
        if (!columns.contains('copy_tokens')) {
          await db.execute(
            'ALTER TABLE messages ADD COLUMN copy_tokens INTEGER NOT NULL DEFAULT 1',
          );
        }
        if (!hadCopies) {
          await db.execute(
            'ALTER TABLE messages ADD COLUMN copies_remaining INTEGER NOT NULL DEFAULT 1 CHECK (copies_remaining BETWEEN 0 AND 8)',
          );
          // Preserve the remaining budget, never reissue old grants.
          await db.execute(
            "UPDATE messages SET copies_remaining = MAX(0, MIN(8, copy_tokens)) WHERE forwarding_policy = 'binarySprayAndWait'",
          );
        }
        final tables = (await db.rawQuery(
          "SELECT name FROM sqlite_master WHERE type = 'table'",
        )).map((row) => row['name']).toSet();
        if (!tables.contains('forwarding_transfers')) {
          await _createRoutingTables(db);
        }
        if (!tables.contains('online_uploads')) {
          await db.execute(
            'CREATE TABLE online_uploads (message_id TEXT PRIMARY KEY)',
          );
        }
        if (!tables.contains('message_transfers')) {
          await _createMessageTransfersTable(db);
        }
        if (!tables.contains('received_spray_transfers')) {
          await _createReceivedSprayTransfersTable(db);
        }
        if (!tables.contains('receipt_transfers')) {
          await _createReceiptTransfersTable(db);
        }
      },
    );

    return _database!;
  }

  Future<bool> saveDevicePublicKey(String deviceId, String publicKey) async {
    final db = await database;

    return db.transaction((txn) async {
      final rows = await txn.query(
        'device_public_keys',
        where: 'device_id = ?',
        whereArgs: [deviceId],
        limit: 1,
      );

      if (rows.isNotEmpty) {
        final existingKey = rows.first['public_key'] as String;

        return existingKey == publicKey;
      }

      await txn.insert('device_public_keys', {
        'device_id': deviceId,
        'public_key': publicKey,
        'created_at': DateTime.now().toUtc().toIso8601String(),
      }, conflictAlgorithm: ConflictAlgorithm.abort);

      return true;
    });
  }

  Future<String?> getDevicePublicKey(String deviceId) async {
    final db = await database;

    final rows = await db.query(
      'device_public_keys',
      where: 'device_id = ?',
      whereArgs: [deviceId],
      limit: 1,
    );

    if (rows.isEmpty) {
      return null;
    }

    return rows.first['public_key'] as String;
  }

  Future<Map<String, String>> getAllDevicePublicKeys() async {
    final db = await database;

    final rows = await db.query('device_public_keys');

    return {
      for (final row in rows)
        row['device_id'] as String: row['public_key'] as String,
    };
  }

  Future<bool> markDevicePublicKeyAsVerified({
    required String deviceId,
    required String expectedPublicKey,
  }) async {
    final db = await database;

    return db.transaction((txn) async {
      final updatedRows = await txn.update(
        'device_public_keys',
        {
          'is_verified': 1,
          'verified_at': DateTime.now().toUtc().toIso8601String(),
        },
        where: '''
          device_id = ?
          AND public_key = ?
          AND is_verified = 0
        ''',
        whereArgs: [deviceId, expectedPublicKey],
      );

      if (updatedRows == 1) {
        return true;
      }

      final rows = await txn.query(
        'device_public_keys',
        where: '''
          device_id = ?
          AND public_key = ?
          AND is_verified = 1
        ''',
        whereArgs: [deviceId, expectedPublicKey],
        limit: 1,
      );

      return rows.isNotEmpty;
    });
  }

  Future<String?> getVerifiedDevicePublicKey(String deviceId) async {
    final db = await database;

    final rows = await db.query(
      'device_public_keys',
      columns: ['public_key'],
      where: 'device_id = ? AND is_verified = ?',
      whereArgs: [deviceId, 1],
      limit: 1,
    );

    if (rows.isEmpty) {
      return null;
    }

    return rows.first['public_key'] as String;
  }

  Future<void> revokeDevicePublicKeyVerification(String deviceId) async {
    final db = await database;

    await db.update(
      'device_public_keys',
      {'is_verified': 0, 'verified_at': null},
      where: 'device_id = ?',
      whereArgs: [deviceId],
    );
  }

  Future<bool> insertMessage(Message message) async {
    final db = await database;
    final rowId = await db.insert(
      'messages',
      message.toMap(),
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );

    return rowId != 0;
  }

  // Reserve before sending. Never refund an ambiguous transmission:
  // the remote peer may already have persisted its allocation.
  Future<Map<String, Object?>?> reserveSprayTransfer({
    required String messageId,
    required String peerDeviceId,
    required String localDeviceId,
    required DateTime now,
    bool existingOnly = false,
  }) async {
    if (messageId.isEmpty ||
        peerDeviceId.isEmpty ||
        localDeviceId.isEmpty ||
        peerDeviceId == localDeviceId) {
      return null;
    }
    final db = await database;
    return db.transaction<Map<String, Object?>?>((txn) async {
      final rows = await txn.query(
        'messages',
        where: 'id = ?',
        whereArgs: [messageId],
        limit: 1,
      );
      if (rows.isEmpty) return null;
      final message = Message.fromMap(rows.single);
      if (message.forwardingPolicy != ForwardingPolicy.binarySprayAndWait ||
          !message.hasAuthenticatedMetadata ||
          !message.expiresAt.isAfter(now.toUtc()) ||
          !['pending', 'sent', 'forwarded'].contains(message.status) ||
          message.receiverId == localDeviceId ||
          peerDeviceId == message.senderId ||
          peerDeviceId == message.receiverId ||
          message.hopCount < 0 ||
          message.hopCount >= 4) {
        return null;
      }
      final existing = await txn.query(
        'message_transfers',
        where: 'message_id = ? AND peer_device_id = ?',
        whereArgs: [messageId, peerDeviceId],
        limit: 1,
      );
      if (existing.isNotEmpty) {
        return existing.single['status'] == 'reserved' ? existing.single : null;
      }
      if (existingOnly || message.copiesRemaining <= 1) return null;
      final legacy = await txn.query(
        'forwarding_transfers',
        where: 'message_id = ? AND peer_id = ?',
        whereArgs: [messageId, peerDeviceId],
        limit: 1,
      );
      if (legacy.isNotEmpty) return null;
      final allocation = message.copiesRemaining ~/ 2;
      final transfer = <String, Object?>{
        'message_id': messageId,
        'peer_device_id': peerDeviceId,
        'transfer_id': Uuid().v4(),
        'copies_transferred': allocation,
        'status': 'reserved',
        'created_at': now.toUtc().toIso8601String(),
        'confirmed_at': null,
      };
      final updated = await txn.update(
        'messages',
        {'copies_remaining': message.copiesRemaining - allocation},
        where: 'id = ? AND copies_remaining = ?',
        whereArgs: [messageId, message.copiesRemaining],
      );
      if (updated != 1) throw StateError('Copy reservation failed');
      await txn.insert('message_transfers', transfer);
      return transfer;
    });
  }

  // Caller must authenticate the acknowledgement before invoking this.
  Future<bool> confirmSprayTransfer({
    required String messageId,
    required String peerDeviceId,
    required String transferId,
    required DateTime now,
  }) async {
    final db = await database;
    return db.transaction<bool>((txn) async {
      final rows = await txn.query(
        'message_transfers',
        where: 'message_id = ? AND peer_device_id = ? AND transfer_id = ?',
        whereArgs: [messageId, peerDeviceId, transferId],
        limit: 1,
      );
      if (rows.isEmpty) return false;
      if (rows.single['status'] == 'confirmed') return true;
      return await txn.update(
            'message_transfers',
            {
              'status': 'confirmed',
              'confirmed_at': now.toUtc().toIso8601String(),
            },
            where: 'transfer_id = ? AND status = ?',
            whereArgs: [transferId, 'reserved'],
          ) ==
          1;
    });
  }

  // Caller must establish the peer identity before accepting a transfer.
  // A duplicate may be acknowledged again, but never credits extra copies.
  Future<SprayReceiveResult> acceptSprayTransfer({
    required SprayTransfer transfer,
    required String localDeviceId,
    required String connectedPeerId,
    required DateTime now,
  }) async {
    final message = transfer.message;
    if (message.forwardingPolicy != ForwardingPolicy.binarySprayAndWait ||
        !transfer.isAddressedTo(
          localDeviceId: localDeviceId,
          connectedPeerId: connectedPeerId,
          now: now,
        ) ||
        message.senderId == localDeviceId ||
        message.receiverId == localDeviceId ||
        !message.hasAuthenticatedMetadata ||
        message.createdAt.toUtc().isAfter(
          now.toUtc().add(const Duration(minutes: 5)),
        )) {
      return SprayReceiveResult.rejected;
    }
    final db = await database;
    return db.transaction<SprayReceiveResult>((txn) async {
      final transfers = await txn.query(
        'received_spray_transfers',
        where: 'transfer_id = ?',
        whereArgs: [transfer.transferId],
        limit: 1,
      );
      final messages = await txn.query(
        'messages',
        where: 'id = ?',
        whereArgs: [message.id],
        limit: 1,
      );
      if (transfers.isNotEmpty) {
        final row = transfers.single;
        if (row['message_id'] != message.id ||
            row['sender_device_id'] != connectedPeerId ||
            row['receiver_device_id'] != localDeviceId ||
            row['copies_transferred'] != transfer.copiesTransferred ||
            messages.isEmpty) {
          return SprayReceiveResult.rejected;
        }
        final stored = Message.fromMap(messages.single);
        if (stored.senderId != message.senderId ||
            stored.receiverId != message.receiverId ||
            stored.createdAt.toUtc() != message.createdAt.toUtc() ||
            stored.encryptedPayload != message.encryptedPayload ||
            stored.hopCount != message.hopCount) {
          return SprayReceiveResult.rejected;
        }
        return SprayReceiveResult.duplicate;
      }
      // Do not merge budgets from different paths or legacy chat packets.
      if (messages.isNotEmpty) return SprayReceiveResult.rejected;
      final relay = message.copyWith(
        text: '',
        status: 'pending',
        isRead: true,
        copiesRemaining: transfer.copiesTransferred,
      );
      await txn.insert(
        'messages',
        relay.toMap(),
        conflictAlgorithm: ConflictAlgorithm.abort,
      );
      await txn.insert('received_spray_transfers', {
        'transfer_id': transfer.transferId,
        'message_id': message.id,
        'sender_device_id': connectedPeerId,
        'receiver_device_id': localDeviceId,
        'copies_transferred': transfer.copiesTransferred,
        'received_at': now.toUtc().toIso8601String(),
      }, conflictAlgorithm: ConflictAlgorithm.abort);
      return SprayReceiveResult.accepted;
    });
  }

  Future<bool> insertReceipt(Receipt receipt) async {
    if (!receipt.isAuthenticated) {
      throw StateError('Cannot persist an unauthenticated receipt');
    }

    final db = await database;

    return db.transaction((txn) async {
      final before = await txn.query(
        'receipts',
        where: 'id = ?',
        whereArgs: [receipt.id],
        limit: 1,
      );
      await _upsertAuthenticatedReceipt(txn, receipt, status: 'pending');
      return before.isEmpty ||
          Receipt.fromMap(before.first).status == 'discarded' ||
          !Receipt.fromMap(before.first).isAuthenticated;
    });
  }

  Future<bool> insertMessageWithReceipt(
    Message message,
    Receipt receipt,
  ) async {
    if (!receipt.isAuthenticated ||
        receipt.type != 'delivery_ack' ||
        receipt.messageId != message.id) {
      throw StateError('Invalid delivery receipt');
    }

    final db = await database;

    return db.transaction((txn) async {
      final existingMessages = await txn.query(
        'messages',
        where: 'id = ?',
        whereArgs: [message.id],
        limit: 1,
      );

      final isNewMessage = existingMessages.isEmpty;

      if (isNewMessage) {
        await txn.insert(
          'messages',
          message.toMap(),
          conflictAlgorithm: ConflictAlgorithm.abort,
        );
      } else {
        final existing = Message.fromMap(existingMessages.first);

        if (existing.senderId != message.senderId ||
            existing.receiverId != message.receiverId ||
            existing.encryptedPayload != message.encryptedPayload) {
          throw StateError('Conflicting message ID: ${message.id}');
        }
      }

      await _upsertAuthenticatedReceipt(txn, receipt, status: 'pending');

      return isNewMessage;
    });
  }

  Future<Receipt?> getReceiptById(String receiptId) async {
    final db = await database;

    final rows = await db.query(
      'receipts',
      where: 'id = ?',
      whereArgs: [receiptId],
      limit: 1,
    );

    if (rows.isEmpty) {
      return null;
    }

    return Receipt.fromMap(rows.first);
  }

  Future<List<Receipt>> getPendingReceipts() async {
    final db = await database;
    final rows = await db.query(
      'receipts',
      where: 'status IN (?, ?) AND julianday(created_at) > julianday(?)',
      whereArgs: [
        'pending',
        'forwarded',
        DateTime.now()
            .toUtc()
            .subtract(const Duration(hours: 48))
            .toIso8601String(),
      ],
      orderBy: 'created_at ASC',
    );
    return rows.map(Receipt.fromMap).toList();
  }

  Future<bool> reserveReceiptAttempt(Receipt receipt, String peerId) async {
    final db = await database;
    final now = DateTime.now().millisecondsSinceEpoch;
    return db.transaction<bool>((txn) async {
      final rows = await txn.query(
        'receipt_transfers',
        where: 'receipt_id = ? AND peer_device_id = ?',
        whereArgs: [receipt.id, peerId],
      );
      if (rows.isNotEmpty) {
        final row = rows.single;
        final attempts = row['attempts'] as int;
        if (row['confirmed'] == 1 ||
            attempts >= 10 ||
            now - (row['last_attempt_ms'] as int) < 15000) {
          return false;
        }
        await txn.update(
          'receipt_transfers',
          {'attempts': attempts + 1, 'last_attempt_ms': now},
          where: 'receipt_id = ? AND peer_device_id = ?',
          whereArgs: [receipt.id, peerId],
        );
      } else {
        if (peerId != receipt.receiverId) {
          final count =
              Sqflite.firstIntValue(
                await txn.rawQuery(
                  'SELECT COUNT(*) FROM receipt_transfers WHERE receipt_id = ? AND peer_device_id != ?',
                  [receipt.id, receipt.receiverId],
                ),
              ) ??
              0;
          if (count >= 4) return false;
        }
        await txn.insert('receipt_transfers', {
          'receipt_id': receipt.id,
          'peer_device_id': peerId,
          'attempts': 1,
          'last_attempt_ms': now,
        });
      }
      return true;
    });
  }

  Future<bool> confirmReceiptAttempt(String receiptId, String peerId) async {
    final db = await database;
    return await db.update(
          'receipt_transfers',
          {'confirmed': 1},
          where: 'receipt_id = ? AND peer_device_id = ?',
          whereArgs: [receiptId, peerId],
        ) ==
        1;
  }

  Future<void> updateReceiptStatus(String receiptId, String status) async {
    if (status != 'forwarded' && status != 'delivered') {
      throw ArgumentError('Invalid receipt status: $status');
    }

    final db = await database;

    await db.update(
      'receipts',
      {'status': status},
      where: 'id = ? AND status = ?',
      whereArgs: [receiptId, 'pending'],
    );
  }

  Future<Message?> processFinalReceipt(
    Receipt receipt,
    String localDeviceId,
  ) async {
    if (receipt.receiverId != localDeviceId) {
      return null;
    }

    final targetRank = switch (receipt.type) {
      'delivery_ack' => 2,
      'read_ack' => 3,
      _ => null,
    };

    if (targetRank == null) {
      return null;
    }

    final newStatus = targetRank == 2 ? 'delivered' : 'read';

    final db = await database;

    return db.transaction((txn) async {
      final rows = await txn.query(
        'messages',
        where: 'id = ?',
        whereArgs: [receipt.messageId],
        limit: 1,
      );

      if (rows.isEmpty) {
        return null;
      }

      final message = Message.fromMap(rows.first);

      if (message.senderId != localDeviceId ||
          message.senderId != receipt.receiverId ||
          message.receiverId != receipt.senderId) {
        return null;
      }

      if (message.status == 'failed') {
        return null;
      }

      const statusRanks = Message.statusRanks;

      final currentRank = message.status == 'expired'
          ? 0
          : statusRanks[message.status];

      if (currentRank == null) {
        return null;
      }

      final existingReceipts = await txn.query(
        'receipts',
        where: 'id = ?',
        whereArgs: [receipt.id],
        limit: 1,
      );

      if (existingReceipts.isNotEmpty) {
        final existing = Receipt.fromMap(existingReceipts.first);

        if (!existing.isAuthenticated || existing.status == 'discarded') {
          await _upsertAuthenticatedReceipt(txn, receipt, status: 'delivered');
        } else {
          await _upsertAuthenticatedReceipt(txn, receipt, status: 'delivered');
          await txn.update(
            'receipts',
            {'status': 'delivered'},
            where: 'id = ?',
            whereArgs: [receipt.id],
          );
        }
      } else {
        await _upsertAuthenticatedReceipt(txn, receipt, status: 'delivered');
      }

      if (targetRank > currentRank) {
        await txn.update(
          'messages',
          {'status': newStatus},
          where: 'id = ?',
          whereArgs: [message.id],
        );

        return message.copyWith(status: newStatus);
      }

      return message;
    });
  }

  Future<List<Message>> getAllMessages() async {
    final db = await database;
    final rows = await db.query('messages', orderBy: 'created_at ASC');
    return rows.map(Message.fromMap).toList();
  }

  Future<Map<String, int>> getUnreadCounts(String localDeviceId) async {
    final db = await database;

    final rows = await db.rawQuery(
      '''
      SELECT
        sender_id,
        COUNT(*) AS unread_count
      FROM messages
      WHERE receiver_id = ?
        AND is_read = 0
      GROUP BY sender_id
      ''',
      [localDeviceId],
    );

    return {
      for (final row in rows)
        row['sender_id'] as String: row['unread_count'] as int,
    };
  }

  Future<List<Message>> getUnreadMessages(
    String localDeviceId,
    String peerId,
  ) async {
    final db = await database;
    final rows = await db.query(
      'messages',
      where: '''
        sender_id = ?
        AND receiver_id = ?
        AND is_read = 0
        AND status = ?
      ''',
      whereArgs: [peerId, localDeviceId, 'received'],
      orderBy: 'created_at ASC',
    );
    return rows.map(Message.fromMap).toList();
  }

  Future<void> markMessagesAsRead(
    String localDeviceId,
    String peerId,
    List<String> messageIds,
    List<Receipt> readReceipts,
  ) async {
    if (messageIds.isEmpty) return;
    if (readReceipts.any(
      (receipt) =>
          !receipt.isAuthenticated ||
          receipt.type != 'read_ack' ||
          receipt.senderId != localDeviceId ||
          receipt.receiverId != peerId,
    )) {
      throw StateError('Invalid read receipt');
    }

    final receiptsByMessageId = {
      for (final receipt in readReceipts) receipt.messageId: receipt,
    };
    final db = await database;

    await db.transaction((txn) async {
      for (final messageId in messageIds) {
        final readReceipt = receiptsByMessageId[messageId];
        if (readReceipt != null) {
          await _upsertAuthenticatedReceipt(
            txn,
            readReceipt,
            status: 'pending',
          );
        }
        await txn.update(
          'messages',
          {'is_read': 1},
          where: '''
            id = ? AND sender_id = ? AND receiver_id = ? AND is_read = 0
          ''',
          whereArgs: [messageId, peerId, localDeviceId],
        );
      }
    });
  }

  Future<void> updateMessageStatus(String messageId, String status) async {
    const statusRanks = Message.statusRanks;

    final newRank = statusRanks[status];

    if (newRank == null) {
      throw ArgumentError('Invalid message status: $status');
    }

    final db = await database;

    await db.update(
      'messages',
      {'status': status},
      where: '''
        id = ?
        AND (
          CASE status
            WHEN 'pending' THEN -1
            WHEN 'sent' THEN 0
            WHEN 'forwarded' THEN 1
            WHEN 'delivered' THEN 2
            WHEN 'read' THEN 3
            ELSE 999
          END
        ) < ?
      ''',
      whereArgs: [messageId, newRank],
    );
  }

  Future<List<Message>> getPendingMessages() async {
    final db = await database;
    final rows = await db.query(
      'messages',
      where: 'status = ?',
      whereArgs: ['pending'],
      orderBy: 'created_at ASC',
    );
    return rows.map(Message.fromMap).toList();
  }

  Future<List<Message>> getRetryableMessages(DateTime now) async {
    final db = await database;
    final rows = await db.query(
      'messages',
      where: "(status IN ('pending', 'sent') OR (status = 'forwarded' AND forwarding_policy != 'direct')) AND expires_at > ?",
      whereArgs: [now.toUtc().toIso8601String()],
      orderBy: 'created_at ASC',
    );
    return rows.map(Message.fromMap).toList();
  }

  /// Reserve once per peer. Retries reuse the same grant after a restart.
  Future<List<Message>> getOnlinePendingMessages(
    String localId,
    DateTime now,
  ) async {
    final db = await database;
    final rows = await db.rawQuery(
      """
      SELECT * FROM messages WHERE sender_id = ? AND status IN ('pending','sent','forwarded')
      AND expires_at > ? AND id NOT IN (SELECT message_id FROM online_uploads)
      ORDER BY created_at
    """,
      [localId, now.toUtc().toIso8601String()],
    );
    return rows.map(Message.fromMap).toList();
  }

  Future<void> recordOnlineUpload(String messageId) async {
    final db = await database;
    await db.insert('online_uploads', {
      'message_id': messageId,
    }, conflictAlgorithm: ConflictAlgorithm.ignore);
  }

  Future<int?> reserveTransfer(
    Message message,
    String peerId,
    DateTime now,
  ) async {
    final db = await database;
    return db.transaction((txn) async {
      final rows = await txn.query(
        'messages',
        where: 'id = ?',
        whereArgs: [message.id],
        limit: 1,
      );
      if (rows.isEmpty) return null;
      final current = Message.fromMap(rows.first);
      if (current.forwardingPolicy == ForwardingPolicy.binarySprayAndWait ||
          !current.expiresAt.isAfter(now) ||
          !['pending', 'sent', 'forwarded'].contains(current.status)) {
        return null;
      }
      final transfers = await txn.query(
        'forwarding_transfers',
        where: 'message_id = ? AND peer_id = ?',
        whereArgs: [message.id, peerId],
      );
      if (transfers.isNotEmpty) {
        final transfer = transfers.first;
        if (transfer['acknowledged'] == 1) return null;
        final attempts = transfer['attempts'] as int;
        final last = DateTime.parse(transfer['last_attempt_at'] as String);
        final delay = Duration(
          seconds: (5 * (1 << (attempts - 1).clamp(0, 6).toInt()))
              .clamp(5, 300)
              .toInt(),
        );
        if (now.difference(last) < delay) return null;
        await txn.update(
          'forwarding_transfers',
          {
            'attempts': attempts + 1,
            'last_attempt_at': now.toUtc().toIso8601String(),
          },
          where: 'message_id = ? AND peer_id = ?',
          whereArgs: [message.id, peerId],
        );
        return transfer['tokens'] as int;
      }
      final destination = peerId == current.receiverId;
      final grant = current.forwardingPolicy.grant(
        tokens: current.copyTokens,
        destination: destination,
      );
      if (grant == 0) return null;
      await txn.insert('forwarding_transfers', {
        'message_id': message.id,
        'peer_id': peerId,
        'tokens': grant,
        'attempts': 1,
        'last_attempt_at': now.toUtc().toIso8601String(),
        'acknowledged': 0,
      });
      return grant;
    });
  }

  Future<bool> acknowledgeTransfer(String messageId, String peerId) async {
    final db = await database;
    final count = await db.update(
      'forwarding_transfers',
      {'acknowledged': 1},
      where: 'message_id = ? AND peer_id = ?',
      whereArgs: [messageId, peerId],
    );
    return count > 0;
  }

  /// Preserve conversation history. Remove expired relay copies and old diagnostics.
  Future<int> cleanExpiredData(String localId, DateTime now) async {
    if (localId.isEmpty) return 0;
    final db = await database;
    return db.transaction((txn) async {
      final cutoff = now.toUtc().toIso8601String();
      await txn.rawDelete(
        'DELETE FROM forwarding_transfers WHERE message_id IN (SELECT id FROM messages WHERE expires_at <= ?)',
        [cutoff],
      );
      await txn.rawDelete(
        'DELETE FROM online_uploads WHERE message_id IN (SELECT id FROM messages WHERE expires_at <= ?)',
        [cutoff],
      );
      final removed = await txn.delete(
        'messages',
        where: 'expires_at <= ? AND sender_id != ? AND receiver_id != ?',
        whereArgs: [cutoff, localId, localId],
      );
      final logCutoff = now
          .toUtc()
          .subtract(const Duration(days: 7))
          .toIso8601String();
      await txn.delete(
        'network_logs',
        where: 'timestamp < ?',
        whereArgs: [logCutoff],
      );
      await txn.delete(
        'receipts',
        where: 'created_at < ?',
        whereArgs: [logCutoff],
      );
      return removed;
    });
  }

  Future<bool> recordMessageAttempt(
    String messageId,
    DateTime attemptedAt,
  ) async {
    final db = await database;
    final updatedRows = await db.rawUpdate(
      '''
      UPDATE messages
      SET retry_count = retry_count + 1, last_attempt_at = ?
      WHERE id = ? AND status IN (?, ?)
      ''',
      [attemptedAt.toUtc().toIso8601String(), messageId, 'pending', 'sent'],
    );
    return updatedRows == 1;
  }

  Future<int> expireOverdueMessages(DateTime now) async {
    final db = await database;
    return db.update(
      'messages',
      {'status': 'expired'},
      where: 'status IN (?, ?, ?) AND expires_at <= ?',
      whereArgs: [
        'pending',
        'sent',
        'forwarded',
        now.toUtc().toIso8601String(),
      ],
    );
  }

  Future<List<Message>> getLegacyOutgoingMessages(String localDeviceId) async {
    final db = await database;
    final rows = await db.query(
      'messages',
      where: '''
        sender_id = ?
        AND status IN (?, ?, ?)
      ''',
      whereArgs: [localDeviceId, 'pending', 'sent', 'forwarded'],
      orderBy: 'created_at ASC',
    );
    return rows
        .map(Message.fromMap)
        .where(
          (message) =>
              message.encryptedPayload == null || message.usesLegacyEncryption,
        )
        .toList();
  }

  Future<void> updateEncryptedPayload(String messageId, String payload) async {
    final db = await database;
    await db.update(
      'messages',
      {'encrypted_payload': payload},
      where: 'id = ? AND status IN (?, ?, ?)',
      whereArgs: [messageId, 'pending', 'sent', 'forwarded'],
    );
  }

  Future<void> markMessageFailed(String messageId) async {
    final db = await database;
    await db.update(
      'messages',
      {'status': 'failed'},
      where: 'id = ? AND status IN (?, ?, ?)',
      whereArgs: [messageId, 'pending', 'sent', 'forwarded'],
    );
  }

  Future<List<Message>> getMessagesForReceiver(String receiverId) async {
    final db = await database;

    final maps = await db.query(
      'messages',
      where: 'receiver_id = ? AND status = ?',
      whereArgs: [receiverId, 'pending'],
      orderBy: 'created_at ASC',
    );

    return maps.map((map) => Message.fromMap(map)).toList();
  }

  Future<List<Message>> getConversation(
    String localDeviceId,
    String peerDeviceId,
  ) async {
    final db = await database;

    final rows = await db.query(
      'messages',
      where: '''
        (sender_id = ? AND receiver_id = ?)
        OR
        (sender_id = ? AND receiver_id = ?)
      ''',
      whereArgs: [localDeviceId, peerDeviceId, peerDeviceId, localDeviceId],
      orderBy: 'created_at ASC',
    );

    return rows.map(Message.fromMap).toList();
  }

  Future<List<String>> getConversationPeerIds(String localDeviceId) async {
    final db = await database;

    final rows = await db.rawQuery(
      '''
      SELECT
        CASE
          WHEN sender_id = ? THEN receiver_id
          ELSE sender_id
        END AS peer_id,
        MAX(created_at) AS last_message_at
      FROM messages
      WHERE sender_id = ? OR receiver_id = ?
      GROUP BY peer_id
      ORDER BY last_message_at DESC
      ''',
      [localDeviceId, localDeviceId, localDeviceId],
    );

    return rows
        .map((row) => row['peer_id'] as String)
        .where((id) => id.isNotEmpty && id != localDeviceId)
        .toList();
  }

  Future<Message?> getLastConversationMessage(
    String localDeviceId,
    String peerDeviceId,
  ) async {
    final db = await database;

    final rows = await db.query(
      'messages',
      where: '''
        (sender_id = ? AND receiver_id = ?)
        OR
        (sender_id = ? AND receiver_id = ?)
      ''',
      whereArgs: [localDeviceId, peerDeviceId, peerDeviceId, localDeviceId],
      orderBy: 'created_at DESC',
      limit: 1,
    );

    if (rows.isEmpty) {
      return null;
    }

    return Message.fromMap(rows.first);
  }

  Future<Message?> getMessageById(String messageId) async {
    final db = await database;

    final maps = await db.query(
      'messages',
      where: 'id = ?',
      whereArgs: [messageId],
      limit: 1,
    );

    if (maps.isEmpty) {
      return null;
    }

    return Message.fromMap(maps.first);
  }

  Future<void> migrateLegacySenderId(String deviceId) async {
    final db = await database;
    await db.update(
      'messages',
      {'sender_id': deviceId},
      where: 'sender_id = ?',
      whereArgs: ['phone_a'],
    );
  }

  Future<int> insertNetworkLog(NetworkLog log) async {
    final db = await database;

    return db.insert('network_logs', log.toMap());
  }

  Future<List<NetworkLog>> getNetworkLogs({
    String? eventType,
    int limit = 200,
  }) async {
    final db = await database;

    final rows = await db.query(
      'network_logs',
      where: eventType == null ? null : 'event_type = ?',
      whereArgs: eventType == null ? null : [eventType],
      orderBy: 'timestamp DESC, id DESC',
      limit: limit,
    );

    return rows.map(NetworkLog.fromMap).toList();
  }

  Future<int> getNetworkLogCount() async {
    final db = await database;

    final result = await db.rawQuery(
      'SELECT COUNT(*) AS total FROM network_logs',
    );

    return Sqflite.firstIntValue(result) ?? 0;
  }

  Future<List<NetworkLog>> getAllNetworkLogs() async {
    final db = await database;

    final rows = await db.query(
      'network_logs',
      orderBy: 'timestamp ASC, id ASC',
    );

    return rows.map(NetworkLog.fromMap).toList();
  }

  Future<void> clearNetworkLogs() async {
    final db = await database;
    await db.delete('network_logs');
  }

  Future<void> close() async {
    final db = _database;
    _database = null;
    await db?.close();
  }
}
