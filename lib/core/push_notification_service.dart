import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import '../firebase_options.dart';
import 'manpower_api.dart';

/// Android OS notifications for durable, role-targeted Manpower inbox events.
/// Firebase Android options are generated from the checked-in client config.
/// Keep the Firebase Admin service-account credentials private.
class PushNotificationService {
  PushNotificationService._();
  static final PushNotificationService instance = PushNotificationService._();

  static const _channelId = 'cytech_manpower_alerts';
  static const _channelName = 'Cytech Manpower alerts';

  final FlutterLocalNotificationsPlugin _local =
      FlutterLocalNotificationsPlugin();
  ManpowerApi? _api;
  String? _latestFid;
  String? _registeredFid;
  String? _registeredBearer;
  bool _initialized = false;
  bool _notificationsAllowed = false;
  bool _pendingTap = false;
  String? _pendingNotificationId;
  void Function(String? notificationId)? _openInbox;
  void Function()? _onRealtimeChange;

  Future<void> initialize() async {
    if (_initialized) return;
    try {
      await Firebase.initializeApp(options: DefaultFirebaseOptions.android);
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
        onDidReceiveNotificationResponse: (response) => _handleTap(response.payload),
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
      if (localLaunch?.didNotificationLaunchApp == true)
        _handleTap(localLaunch?.notificationResponse?.payload);
    } catch (error) {
      // The server notification still opens the app even if foreground local
      // notification support is unavailable on this device.
      // ignore: avoid_print
      print('Cytech foreground notification setup is unavailable: $error');
    }

    FirebaseMessaging.onMessage.listen((message) {
      unawaited(_showForegroundNotification(message));
      _onRealtimeChange?.call();
    });
    FirebaseMessaging.onMessageOpenedApp.listen((message) {
      _onRealtimeChange?.call();
      _handleTap(message.data['notificationId']);
    });
    FirebaseMessaging.instance.onRegistered.listen((fid) {
      _latestFid = fid;
      if (_api != null && _notificationsAllowed) {
        unawaited(_registerFid(fid));
      }
    });
    FirebaseMessaging.instance.onUnregistered.listen((fid) {
      final api = _api;
      if (api != null) unawaited(_unregisterFid(api, fid));
      if (_latestFid == fid) _latestFid = null;
      if (_registeredFid == fid) _registeredFid = null;
    });
    try {
      final initialMessage = await FirebaseMessaging.instance.getInitialMessage();
      if (initialMessage != null) _handleTap(initialMessage.data['notificationId']);
    } catch (error) {
      // ignore: avoid_print
      print('Cytech launch notification could not be read: $error');
    }
  }

  /// Refresh the signed-in SQL snapshot on any foreground push. The AppStore
  /// revision bridge updates GetX observers without replacing a live route.
  void setRealtimeRefreshHandler(void Function()? handler) {
    _onRealtimeChange=handler;
  }

  void setInboxTapHandler(void Function(String? notificationId) handler) {
    _openInbox = handler;
    _deliverPendingTap();
  }

  Future<void> bindSession(ManpowerApi api) async {
    if (!_initialized) await initialize();
    if (!_initialized) return;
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
      await FirebaseMessaging.instance.register();
      final fid = _latestFid;
      if (fid != null && fid.isNotEmpty) await _registerFid(fid);
      _deliverPendingTap();
    } catch (error) {
      // API sign-in remains successful if notification permission or FCM is
      // temporarily unavailable. Registration is retried on the next login.
      // ignore: avoid_print
      print('Cytech push registration is unavailable: $error');
    }
  }

  Future<void> unregisterSession(ManpowerApi api) async {
    final fid = _latestFid;
    try {
      if (fid != null && fid.isNotEmpty) {
        await api.request('POST', '/notifications/devices/unregister',
            body: {'fid': fid});
      }
    } catch (error) {
      // Keep logout available during network interruptions. The server also
      // reassigns this device token to the next account signed in on the phone.
      // ignore: avoid_print
      print('Cytech push unregistration will be retried on next sign-in: $error');
    } finally {
      if (identical(_api, api)) _api = null;
      _notificationsAllowed = false;
      _registeredFid = null;
      _registeredBearer = null;
    }
  }

  void clearSessionBinding(ManpowerApi api) {
    if (identical(_api, api)) _api = null;
    _notificationsAllowed = false;
    _registeredFid = null;
    _registeredBearer = null;
  }

  Future<void> _registerFid(String fid) async {
    final api = _api;
    if (api == null || !_notificationsAllowed) return;
    try {
      if (_registeredFid == fid && _registeredBearer == api.token) return;
      await api.request('POST', '/notifications/devices',
          body: {'fid': fid});
      _registeredFid = fid;
      _registeredBearer = api.token;
    } catch (error) {
      // The app continues to use the SQL inbox. A later FID registration or
      // login retries device registration without blocking the main workflow.
      // ignore: avoid_print
      print('Cytech push installation sync failed: $error');
    }
  }

  Future<void> _unregisterFid(ManpowerApi api, String fid) async {
    try {
      await api.request('POST', '/notifications/devices/unregister',
          body: {'fid': fid});
    } catch (error) {
      // ignore: avoid_print
      print('Cytech push installation cleanup failed: $error');
    }
  }

  Future<void> _showForegroundNotification(RemoteMessage message) async {
    final notification = message.notification;
    if (notification == null) return;
    try {
      await _local.show(
        id: _notificationId(message.data['notificationId'] ?? message.messageId),
        title: notification.title ?? 'Cytech Manpower',
        body: notification.body ?? '',
        notificationDetails: const NotificationDetails(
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

  void _handleTap(String? notificationId) {
    _pendingTap = true;
    if(notificationId!=null&&notificationId.trim().isNotEmpty)
      _pendingNotificationId=notificationId;
    _deliverPendingTap();
  }

  void _deliverPendingTap() {
    final handler = _openInbox;
    if (!_pendingTap || _api == null || handler == null) return;
    final notificationId=_pendingNotificationId;
    _pendingTap = false;
    _pendingNotificationId = null;
    WidgetsBinding.instance.addPostFrameCallback((_) => handler(notificationId));
  }

  int _notificationId(String? value) {
    if (value == null || value.isEmpty) return DateTime.now().millisecondsSinceEpoch;
    return value.codeUnits.fold<int>(0, (result, unit) =>
        (result * 31 + unit) & 0x7fffffff);
  }
}
