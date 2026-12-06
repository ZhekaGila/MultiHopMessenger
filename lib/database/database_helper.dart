import 'package:path/path.dart';
import 'package:sqflite/sqflite.dart';

import '../models/network_log.dart';
import '../models/message.dart';
import '../models/receipt.dart';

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

  Future<Database> get database async {
    if (_database != null) return _database!;

    final databasePath = await getDatabasesPath();
    final path = join(databasePath, 'multihop_messenger.db');

    _database = await openDatabase(
      path,
      version: 8,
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
            expires_at TEXT NOT NULL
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
      where: 'status = ?',
      whereArgs: ['pending'],
      orderBy: 'created_at ASC',
    );

    return rows.map(Receipt.fromMap).toList();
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

      if (message.status == 'failed' || message.status == 'expired') {
        return null;
      }

      const statusRanks = {
        'pending': 0,
        'forwarded': 1,
        'delivered': 2,
        'read': 3,
      };

      final currentRank = statusRanks[message.status];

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
    const statusRanks = {
      'pending': 0,
      'forwarded': 1,
      'delivered': 2,
      'read': 3,
    };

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
            WHEN 'pending' THEN 0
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
      where: 'status = ? AND expires_at > ?',
      whereArgs: ['pending', now.toUtc().toIso8601String()],
      orderBy: 'created_at ASC',
    );
    return rows.map(Message.fromMap).toList();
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
      WHERE id = ? AND status = ?
      ''',
      [attemptedAt.toUtc().toIso8601String(), messageId, 'pending'],
    );
    return updatedRows == 1;
  }

  Future<void> expireOverdueMessages(DateTime now) async {
    final db = await database;
    await db.update(
      'messages',
      {'status': 'expired'},
      where: 'status IN (?, ?) AND expires_at <= ?',
      whereArgs: ['pending', 'forwarded', now.toUtc().toIso8601String()],
    );
  }

  Future<List<Message>> getLegacyOutgoingMessages(String localDeviceId) async {
    final db = await database;
    final rows = await db.query(
      'messages',
      where: '''
        sender_id = ?
        AND status IN (?, ?)
      ''',
      whereArgs: [localDeviceId, 'pending', 'forwarded'],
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
      where: 'id = ? AND status IN (?, ?)',
      whereArgs: [messageId, 'pending', 'forwarded'],
    );
  }

  Future<void> markMessageFailed(String messageId) async {
    final db = await database;
    await db.update(
      'messages',
      {'status': 'failed'},
      where: 'id = ? AND status IN (?, ?)',
      whereArgs: [messageId, 'pending', 'forwarded'],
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
