import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app_update.dart';

/// Wraps the app and checks for a custom update on every app open unless the
/// user chose "Later" for that optional version.
///
/// Updates are inert unless [AppUpdateConfig] has a manifest URL, so normal
/// builds and existing tests perform no network or platform calls.
class AppUpdateHost extends ConsumerStatefulWidget {
  const AppUpdateHost({required this.child, super.key});

  final Widget child;

  @override
  ConsumerState<AppUpdateHost> createState() => _AppUpdateHostState();
}

class _AppUpdateHostState extends ConsumerState<AppUpdateHost>
    with WidgetsBindingObserver {
  AppUpdateCheckResult? _pending;
  bool _checking = false;
  bool _wasBackgrounded = false;
  int? _deferredVersionCodeThisSession;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_checkForUpdate());
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      _wasBackgrounded = true;
    } else if (state == AppLifecycleState.resumed && _wasBackgrounded) {
      _wasBackgrounded = false;
      unawaited(_checkForUpdate());
    }
  }

  Future<void> _checkForUpdate() async {
    if (_checking || _pending != null || !mounted) return;
    final AppUpdateConfig config;
    try {
      config = ref.read(appUpdateConfigProvider);
    } on AppUpdateException {
      return;
    }
    final Uri? manifestUrl = config.manifestUrl;
    if (manifestUrl == null) return;
    _checking = true;
    try {
      final AppUpdateCheckResult result = await ref
          .read(appUpdateServiceProvider)
          .check(manifestUrl);
      if (!mounted || _pending != null) return;
      int? dismissedVersionCode = _deferredVersionCodeThisSession;
      if (result.decision == AppUpdateDecision.optional &&
          dismissedVersionCode == null) {
        try {
          dismissedVersionCode = await ref
              .read(appUpdateDismissalStoreProvider)
              .getDismissedVersionCode();
        } on Object {
          dismissedVersionCode = null;
        }
      }
      if (!mounted || _pending != null) return;
      if (!shouldShowAppUpdatePrompt(
        result: result,
        dismissedVersionCode: dismissedVersionCode,
      )) {
        return;
      }
      setState(() => _pending = result);
    } on Object {
      // Startup checks fail silently; the app stays usable offline.
    } finally {
      _checking = false;
    }
  }

  void _dismiss() {
    if (!mounted) return;
    setState(() => _pending = null);
  }

  void _deferVersion(int versionCode) {
    _deferredVersionCodeThisSession = versionCode;
    if (mounted) {
      setState(() => _pending = null);
    }
    unawaited(
      ref
          .read(appUpdateDismissalStoreProvider)
          .setDismissedVersionCode(versionCode),
    );
  }

  @override
  Widget build(BuildContext context) {
    final AppUpdateCheckResult? result = _pending;
    if (result == null) return widget.child;
    final bool mandatory = result.decision == AppUpdateDecision.mandatory;
    final AppUpdateService service = ref.read(appUpdateServiceProvider);
    return Stack(
      children: <Widget>[
        widget.child,
        Positioned.fill(
          child: ModalBarrier(
            dismissible: !mandatory,
            onDismiss: mandatory ? null : _dismiss,
            color: Colors.black54,
          ),
        ),
        Positioned.fill(
          child: SafeArea(
            child: Center(
              child: AppUpdateDialog(
                key: ValueKey<int>(result.manifest.versionCode),
                manifest: result.manifest,
                mandatory: mandatory,
                service: service,
                onDismiss: _dismiss,
                onLater: () => _deferVersion(result.manifest.versionCode),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

enum _UpdateDialogPhase {
  prompt,
  downloading,
  installing,
  permissionRequired,
  readyToInstall,
  error,
}

class AppUpdateDialog extends StatefulWidget {
  const AppUpdateDialog({
    required this.manifest,
    required this.mandatory,
    required this.service,
    required this.onDismiss,
    required this.onLater,
    super.key,
  });

  final AppUpdateManifest manifest;
  final bool mandatory;
  final AppUpdateService service;
  final VoidCallback onDismiss;
  final VoidCallback onLater;

  @override
  State<AppUpdateDialog> createState() => _AppUpdateDialogState();
}

class _AppUpdateDialogState extends State<AppUpdateDialog> {
  _UpdateDialogPhase _phase = _UpdateDialogPhase.prompt;
  int _receivedBytes = 0;
  int? _totalBytes;
  String? _error;
  File? _apk;

  Future<void> _startUpdate() async {
    setState(() {
      _phase = _UpdateDialogPhase.downloading;
      _receivedBytes = 0;
      _totalBytes = null;
      _error = null;
      _apk = null;
    });
    try {
      final File apk = await widget.service.downloadAndVerify(
        manifest: widget.manifest,
        onProgress: (int received, int? total) {
          if (!mounted) return;
          setState(() {
            _receivedBytes = received;
            _totalBytes = total;
          });
        },
      );
      if (!mounted) return;
      _apk = apk;
      await _launchInstaller();
    } on Object catch (error) {
      _showError(error);
    }
  }

  Future<void> _launchInstaller() async {
    final File? apk = _apk;
    if (apk == null) return;
    setState(() {
      _phase = _UpdateDialogPhase.installing;
      _error = null;
    });
    try {
      final AppUpdateInstallResult result = await widget.service.install(apk);
      if (!mounted) return;
      switch (result) {
        case AppUpdateInstallResult.permissionRequired:
          setState(() => _phase = _UpdateDialogPhase.permissionRequired);
        case AppUpdateInstallResult.installLaunched:
          if (widget.mandatory) {
            setState(() => _phase = _UpdateDialogPhase.readyToInstall);
          } else {
            widget.onDismiss();
          }
      }
    } on Object catch (error) {
      _showError(error);
    }
  }

  Future<void> _openPermissionSettings() async {
    try {
      await widget.service.openInstallPermissionSettings();
    } on Object catch (error) {
      _showError(error);
    }
  }

  void _showError(Object error) {
    if (!mounted) return;
    setState(() {
      _phase = _UpdateDialogPhase.error;
      _error = error is AppUpdateException
          ? error.message
          : 'Update failed. Please try again.';
    });
  }

  void _retry() {
    if (_apk != null) {
      unawaited(_launchInstaller());
    } else {
      unawaited(_startUpdate());
    }
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final AppUpdateManifest manifest = widget.manifest;
    return AlertDialog(
      scrollable: true,
      title: Text(widget.mandatory ? 'Update required' : 'Update available'),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text(
              widget.mandatory
                  ? 'A new version of Ateno is required to continue.'
                  : 'A new version of Ateno is available.',
            ),
            const SizedBox(height: 4),
            Text(
              'Version ${manifest.versionName} (build ${manifest.versionCode})',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            if (manifest.releaseNotes != null) ...<Widget>[
              const SizedBox(height: 12),
              Text('Release notes', style: theme.textTheme.titleSmall),
              const SizedBox(height: 4),
              Text(manifest.releaseNotes!),
            ],
            if (_phase != _UpdateDialogPhase.prompt) ...<Widget>[
              const SizedBox(height: 16),
              ..._buildStatus(theme),
            ],
          ],
        ),
      ),
      actions: _buildActions(),
    );
  }

  List<Widget> _buildStatus(ThemeData theme) {
    switch (_phase) {
      case _UpdateDialogPhase.prompt:
        return const <Widget>[];
      case _UpdateDialogPhase.downloading:
        final int? total = _totalBytes;
        final double? progress = total != null && total > 0
            ? (_receivedBytes / total).clamp(0.0, 1.0).toDouble()
            : null;
        return <Widget>[
          LinearProgressIndicator(value: progress),
          const SizedBox(height: 8),
          Text(_downloadLabel()),
        ];
      case _UpdateDialogPhase.installing:
        return const <Widget>[
          LinearProgressIndicator(),
          SizedBox(height: 8),
          Text('Starting installer…'),
        ];
      case _UpdateDialogPhase.permissionRequired:
        return const <Widget>[
          Text(
            'Android needs permission to install unknown apps from Ateno. '
            'Open the settings, allow it, then try again.',
          ),
        ];
      case _UpdateDialogPhase.readyToInstall:
        return const <Widget>[
          Text('Complete the installation to continue using Ateno.'),
        ];
      case _UpdateDialogPhase.error:
        return <Widget>[
          Text(
            _error ?? 'Update failed. Please try again.',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.error,
            ),
          ),
        ];
    }
  }

  String _downloadLabel() {
    final int? total = _totalBytes;
    if (total != null && total > 0) {
      final int percent = ((_receivedBytes / total) * 100)
          .clamp(0, 100)
          .round();
      return 'Downloading update… $percent%';
    }
    return 'Downloading update… ${(_receivedBytes / 1024).ceil()} KB';
  }

  List<Widget> _buildActions() {
    final bool mandatory = widget.mandatory;
    switch (_phase) {
      case _UpdateDialogPhase.prompt:
        return <Widget>[
          if (!mandatory)
            TextButton(onPressed: widget.onLater, child: const Text('Later')),
          FilledButton(
            onPressed: _startUpdate,
            child: const Text('Update now'),
          ),
        ];
      case _UpdateDialogPhase.downloading:
      case _UpdateDialogPhase.installing:
        return const <Widget>[];
      case _UpdateDialogPhase.permissionRequired:
        return <Widget>[
          if (!mandatory)
            TextButton(onPressed: widget.onLater, child: const Text('Later')),
          OutlinedButton(
            onPressed: _openPermissionSettings,
            child: const Text('Open settings'),
          ),
          FilledButton(
            onPressed: _launchInstaller,
            child: const Text('Try again'),
          ),
        ];
      case _UpdateDialogPhase.readyToInstall:
        return <Widget>[
          FilledButton(
            onPressed: _launchInstaller,
            child: const Text('Install update'),
          ),
        ];
      case _UpdateDialogPhase.error:
        return <Widget>[
          if (!mandatory)
            TextButton(onPressed: widget.onLater, child: const Text('Later')),
          FilledButton(onPressed: _retry, child: const Text('Retry')),
        ];
    }
  }
}
