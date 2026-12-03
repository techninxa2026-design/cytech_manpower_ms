import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import 'manpower_api.dart';

/// Android OS notifications for durable, role-targeted Manpower inbox events.
/// Firebase app values are provided at build time and are intentionally not
/// committed to the repository.
class PushNotificationService {
  PushNotificationService._();
  static final PushNotificationService instance = PushNotificationService._();

  static const _apiKey = String.fromEnvironment('CYTECH_FIREBASE_API_KEY');
  static const _appId = String.fromEnvironment('CYTECH_FIREBASE_APP_ID');
  static const _projectId = String.fromEnvironment('CYTECH_FIREBASE_PROJECT_ID');
  static const _senderId = String.fromEnvironment('CYTECH_FIREBASE_SENDER_ID');
  static const _channelId = 'cytech_manpower_alerts';
  static const _channelName = 'Cytech Manpower alerts';

  final FlutterLocalNotificationsPlugin _local =
      FlutterLocalNotificationsPlugin();
  ManpowerApi? _api;
  String? _latestToken;
  String? _registeredToken;
  String? _registeredBearer;
  bool _initialized = false;
  bool _notificationsAllowed = false;
  bool _pendingTap = false;
  void Function()? _openInbox;

  bool get _hasFirebaseOptions =>
      _apiKey.isNotEmpty &&
      _appId.isNotEmpty &&
      _projectId.isNotEmpty &&
      _senderId.isNotEmpty &&
      ![_apiKey, _appId, _projectId, _senderId]
          .any((value) => value.contains('replace-with'));

  Future<void> initialize() async {
    if (_initialized) return;
    if (!_hasFirebaseOptions) {
      _initialized = true;
      return;
    }

    try {
      await Firebase.initializeApp(
        options: const FirebaseOptions(
          apiKey: _apiKey,
          appId: _appId,
          messagingSenderId: _senderId,
          projectId: _projectId,
        ),
      );
    } catch (error) {
      // ignore: avoid_print
      print('Cytech push initialization is unavailable: $error');
      return;
    }
    _initialized = true;

    try {
      await _local.initialize(
        settings: const InitializationSettings(
          android: AndroidInitializationSettings('ic_stat_cytech'),
        ),
        onDidReceiveNotificationResponse: (_) => _handleTap(),
      );
      final android = _local.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      await android?.createNotificationChannel(
        const AndroidNotificationChannel(
          _channelId,
          _channelName,
          description: 'Important Cytech workforce and site updates.',
          importance: Importance.max,
        ),
      );
      final localLaunch = await _local.getNotificationAppLaunchDetails();
      if (localLaunch?.didNotificationLaunchApp == true) _handleTap();
    } catch (error) {
      // The server notification still opens the app even if foreground local
      // notification support is unavailable on this device.
      // ignore: avoid_print
      print('Cytech foreground notification setup is unavailable: $error');
    }

    FirebaseMessaging.onMessage.listen(_showForegroundNotification);
    FirebaseMessaging.onMessageOpenedApp.listen((_) => _handleTap());
    FirebaseMessaging.instance.onTokenRefresh.listen((token) {
      _latestToken = token;
      if (_api != null && _notificationsAllowed) {
        unawaited(_registerToken(token));
      }
    });
    try {
      final initialMessage = await FirebaseMessaging.instance.getInitialMessage();
      if (initialMessage != null) _handleTap();
    } catch (error) {
      // ignore: avoid_print
      print('Cytech launch notification could not be read: $error');
    }
  }

  void setInboxTapHandler(void Function() handler) {
    _openInbox = handler;
    _deliverPendingTap();
  }

  Future<void> bindSession(ManpowerApi api) async {
    if (!_initialized) await initialize();
    if (!_initialized || !_hasFirebaseOptions) return;
    _api = api;
    try {
      final settings = await FirebaseMessaging.instance.requestPermission(
        alert: true,
        badge: true,
        sound: true,
      );
      _notificationsAllowed =
          settings.authorizationStatus == AuthorizationStatus.authorized ||
          settings.authorizationStatus == AuthorizationStatus.provisional;
      if (!_notificationsAllowed) return;
      _latestToken = await FirebaseMessaging.instance.getToken();
      final token = _latestToken;
      if (token != null && token.isNotEmpty) await _registerToken(token);
      _deliverPendingTap();
    } catch (error) {
      // API sign-in remains successful if notification permission or FCM is
      // temporarily unavailable. Registration is retried on the next login.
      // ignore: avoid_print
      print('Cytech push registration is unavailable: $error');
    }
  }

  Future<void> unregisterSession(ManpowerApi api) async {
    final token = _latestToken;
    try {
      if (token != null && token.isNotEmpty) {
        await api.request('POST', '/notifications/devices/unregister',
            body: {'token': token});
      }
    } catch (error) {
      // Keep logout available during network interruptions. The server also
      // reassigns this device token to the next account signed in on the phone.
      // ignore: avoid_print
      print('Cytech push unregistration will be retried on next sign-in: $error');
    } finally {
      if (identical(_api, api)) _api = null;
      _notificationsAllowed = false;
      _registeredToken = null;
      _registeredBearer = null;
    }
  }

  void clearSessionBinding(ManpowerApi api) {
    if (identical(_api, api)) _api = null;
    _notificationsAllowed = false;
    _registeredToken = null;
    _registeredBearer = null;
  }

  Future<void> _registerToken(String token) async {
    final api = _api;
    if (api == null || !_notificationsAllowed) return;
    try {
      if (_registeredToken == token && _registeredBearer == api.token) return;
      await api.request('POST', '/notifications/devices',
          body: {'token': token});
      _registeredToken = token;
      _registeredBearer = api.token;
    } catch (error) {
      // The app continues to use the SQL inbox. A later token refresh or login
      // retries device registration without blocking the main workflow.
      // ignore: avoid_print
      print('Cytech push token sync failed: $error');
    }
  }

  Future<void> _showForegroundNotification(RemoteMessage message) async {
    final notification = message.notification;
    if (notification == null) return;
    try {
      await _local.show(
        _notificationId(message.data['notificationId'] ?? message.messageId),
        notification.title ?? 'Cytech Manpower',
        notification.body ?? '',
        const NotificationDetails(
          android: AndroidNotificationDetails(
            _channelId,
            _channelName,
            channelDescription: 'Important Cytech workforce and site updates.',
            importance: Importance.max,
            priority: Priority.max,
            icon: 'ic_stat_cytech',
            color: Color(0xFFF4511E),
          ),
        ),
        payload: message.data['notificationId'],
      );
    } catch (error) {
      // ignore: avoid_print
      print('Cytech foreground notification could not be displayed: $error');
    }
  }

  void _handleTap() {
    _pendingTap = true;
    _deliverPendingTap();
  }

  void _deliverPendingTap() {
    final handler = _openInbox;
    if (!_pendingTap || _api == null || handler == null) return;
    _pendingTap = false;
    WidgetsBinding.instance.addPostFrameCallback((_) => handler());
  }

  int _notificationId(String? value) {
    if (value == null || value.isEmpty) return DateTime.now().millisecondsSinceEpoch;
    return value.codeUnits.fold<int>(0, (result, unit) =>
        (result * 31 + unit) & 0x7fffffff);
  }
}
