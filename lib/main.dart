import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'database/database_helper.dart';
import 'models/message.dart';
import 'models/forwarding_policy.dart';

import 'package:shared_preferences/shared_preferences.dart';

import 'models/network_log.dart';
import 'models/spray_transfer.dart';
import 'models/spray_transfer_ack.dart';

import 'package:cryptography/cryptography.dart';

import 'models/receipt.dart';
import 'models/route_entry.dart';
import 'services/device_identity.dart';
import 'services/online_messaging_service.dart';
import 'services/bluetooth_service.dart';
import 'services/routing_service.dart';
import 'services/network_logger.dart';
import 'services/key_management_service.dart';
import 'services/end_to_end_encryption_service.dart';
import 'services/key_verification_service.dart';
import 'services/receipt_authentication_service.dart';

import 'package:flutter/foundation.dart';

import 'theme/mesh_theme.dart';

import 'dart:convert';

import 'screens/network_logs_screen.dart';

import 'widgets/message_status_indicator.dart';
import 'widgets/online_text_input_dialog.dart';
import 'widgets/debug_error_report.dart';

part 'screens/home_screen.dart';
part 'widgets/devices_tab.dart';
part 'widgets/chats_tab.dart';
part 'widgets/conversation_tab.dart';
part 'widgets/new_chat_dialog.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  DebugErrorReport.install();

  try {
    final publicKey = await KeyManagementService.instance.getPublicKey();

    debugPrint('X25519 identity initialized');
    debugPrint('X25519 public key: $publicKey');
  } catch (e) {
    debugPrint('X25519 initialization error: $e');
  }

  runApp(const MultiHopApp());
}

class MultiHopApp extends StatelessWidget {
  const MultiHopApp({super.key});

  @override
  Widget build(BuildContext context) {
    final colorScheme =
        ColorScheme.fromSeed(
          seedColor: meshBlue,
          brightness: Brightness.light,
        ).copyWith(
          primary: meshBlue,
          onPrimary: Colors.white,
          secondary: meshBlueSoft,
          surface: meshSurface,
          onSurface: meshText,
          surfaceContainerHighest: meshSurfaceRaised,
          error: const Color(0xFFB3261E),
        );

    return MaterialApp(
      builder: (context, child) =>
          DebugErrorOverlay(child: child ?? const SizedBox.shrink()),
      debugShowCheckedModeBanner: false,
      title: 'MultiHop Messenger',
      theme: ThemeData(
        colorScheme: colorScheme,
        useMaterial3: true,
        scaffoldBackgroundColor: meshBackground,
        appBarTheme: const AppBarTheme(
          backgroundColor: meshBackground,
          foregroundColor: meshText,
          elevation: 0,
          scrolledUnderElevation: 0,
          titleTextStyle: TextStyle(
            color: meshText,
            fontSize: 16,
            fontWeight: FontWeight.w600,
            letterSpacing: 0,
          ),
        ),
        cardTheme: CardThemeData(
          color: meshSurface,
          surfaceTintColor: Colors.transparent,
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: const BorderSide(color: Color(0xFFE9E5ED)),
          ),
        ),
        dividerTheme: const DividerThemeData(
          color: Color(0xFFE9E5ED),
          thickness: 1,
          space: 1,
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: meshSurfaceRaised,
          hintStyle: const TextStyle(color: meshTextMuted),
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 18,
            vertical: 15,
          ),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: BorderSide.none,
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: Color(0xFFE5E0E9)),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: meshBlue, width: 1.4),
          ),
        ),
        navigationBarTheme: NavigationBarThemeData(
          backgroundColor: meshSurface,
          indicatorColor: meshBlueSoft,
          height: 68,
          labelTextStyle: WidgetStateProperty.resolveWith((states) {
            return TextStyle(
              fontSize: 11,
              fontWeight: states.contains(WidgetState.selected)
                  ? FontWeight.w700
                  : FontWeight.w500,
              color: states.contains(WidgetState.selected)
                  ? meshBlue
                  : meshTextMuted,
            );
          }),
          iconTheme: WidgetStateProperty.resolveWith((states) {
            return IconThemeData(
              color: states.contains(WidgetState.selected)
                  ? meshBlue
                  : meshTextMuted,
            );
          }),
        ),
        snackBarTheme: SnackBarThemeData(
          backgroundColor: const Color(0xFF30283A),
          contentTextStyle: const TextStyle(color: Colors.white),
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      ),
      home: const HomeScreen(),
    );
  }
}
