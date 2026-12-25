import 'dart:async';
import 'dart:io';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app_update.dart';

enum AppUpdateCheckStatus { idle, checking, upToDate, updateAvailable, error }

class AppUpdateControllerState {
  const AppUpdateControllerState({
    this.status = AppUpdateCheckStatus.idle,
    this.includePrereleases = true,
    this.installed,
    this.pendingResult,
    this.latestCheckedManifest,
    this.lastCheckedAt,
    this.errorMessage,
    this.dialogVisible = false,
  });

  final AppUpdateCheckStatus status;
  final bool includePrereleases;
  final InstalledAppInfo? installed;
  final AppUpdateCheckResult? pendingResult;
  final AppUpdateManifest? latestCheckedManifest;
  final DateTime? lastCheckedAt;
  final String? errorMessage;
  final bool dialogVisible;

  AppUpdateControllerState copyWith({
    AppUpdateCheckStatus? status,
    bool? includePrereleases,
    InstalledAppInfo? installed,
    AppUpdateCheckResult? pendingResult,
    bool clearPendingResult = false,
    AppUpdateManifest? latestCheckedManifest,
    DateTime? lastCheckedAt,
    String? errorMessage,
    bool clearError = false,
    bool? dialogVisible,
  }) {
    return AppUpdateControllerState(
      status: status ?? this.status,
      includePrereleases: includePrereleases ?? this.includePrereleases,
      installed: installed ?? this.installed,
      pendingResult: clearPendingResult
          ? null
          : (pendingResult ?? this.pendingResult),
      latestCheckedManifest:
          latestCheckedManifest ?? this.latestCheckedManifest,
      lastCheckedAt: lastCheckedAt ?? this.lastCheckedAt,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      dialogVisible: dialogVisible ?? this.dialogVisible,
    );
  }
}

class AppUpdateController extends StateNotifier<AppUpdateControllerState> {
  AppUpdateController({
    required this.service,
    required this.config,
    this.clock = DateTime.now,
    this.persistPreferences = true,
  }) : super(const AppUpdateControllerState());

  final AppUpdateService service;
  final AppUpdateConfig config;
  final AppUpdateClock clock;
  final bool persistPreferences;
  bool _initialized = false;

  Future<void> loadInstalledInfoOnly() async {
    bool includePrereleases = state.includePrereleases;
    String? lastInstalledTag;
    if (persistPreferences) {
      try {
        includePrereleases = await AppUpdatePreferences.getIncludePrereleases();
        lastInstalledTag = await AppUpdatePreferences.getLastInstalledTag();
      } on Object {
        // Ignore preference read errors.
      }
    }
    try {
      final InstalledAppInfo installed = await service.resolveInstalledInfo(
        lastInstalledTag: lastInstalledTag,
      );
      if (!mounted) return;
      state = state.copyWith(
        includePrereleases: includePrereleases,
        installed: installed,
      );
    } on Object {
      if (mounted) {
        state = state.copyWith(includePrereleases: includePrereleases);
      }
    }
  }

  Future<void> initAndMaybeAutoCheck() async {
    if (_initialized) return;
    _initialized = true;

    bool includePrereleases = true;
    DateTime? lastCheck;
    String? lastInstalledTag;
    if (persistPreferences) {
      try {
        includePrereleases = await AppUpdatePreferences.getIncludePrereleases();
        lastCheck = await AppUpdatePreferences.getLastCheckTime();
        lastInstalledTag = await AppUpdatePreferences.getLastInstalledTag();
      } on Object {
        // Ignore preference read errors and keep defaults.
      }
    }

    InstalledAppInfo? installed;
    try {
      installed = await service.resolveInstalledInfo(
        lastInstalledTag: lastInstalledTag,
      );
    } on AppUpdateException {
      // Non-Android / unmocked test harness: skip startup network calls cleanly.
      if (mounted) {
        state = state.copyWith(includePrereleases: includePrereleases);
      }
      return;
    }

    if (!mounted) return;
    state = state.copyWith(
      includePrereleases: includePrereleases,
      installed: installed,
      lastCheckedAt: lastCheck,
    );

    final DateTime now = clock().toUtc();
    if (lastCheck != null &&
        now.difference(lastCheck) < AppUpdatePreferences.autoCheckInterval) {
      return;
    }

    await checkForUpdates(manual: false);
  }

  Future<void> setIncludePrereleases(bool value) async {
    state = state.copyWith(includePrereleases: value);
    if (persistPreferences) {
      await AppUpdatePreferences.setIncludePrereleases(value);
    }
  }

  Future<AppUpdateCheckResult?> checkForUpdates({required bool manual}) async {
    if (state.status == AppUpdateCheckStatus.checking) return null;
    final Uri? endpoint = config.manifestUrl;
    if (endpoint == null) return null;

    state = state.copyWith(
      status: AppUpdateCheckStatus.checking,
      clearError: true,
    );

    try {
      final String? lastInstalledTag = persistPreferences
          ? await AppUpdatePreferences.getLastInstalledTag()
          : null;
      final AppUpdateCheckResult result = await service.check(
        endpoint,
        includePrereleases: state.includePrereleases,
        lastInstalledTag: lastInstalledTag,
      );
      final DateTime now = clock().toUtc();
      if (persistPreferences) {
        await AppUpdatePreferences.setLastCheckTime(now);
      }
      if (!mounted) return null;

      if (result.decision == AppUpdateDecision.none) {
        state = state.copyWith(
          status: AppUpdateCheckStatus.upToDate,
          installed: result.installed,
          latestCheckedManifest: result.manifest,
          lastCheckedAt: now,
          clearPendingResult: true,
          dialogVisible: false,
        );
        return result;
      }

      String? dismissedTag;
      if (!manual && persistPreferences) {
        dismissedTag = await AppUpdatePreferences.getDismissedTag();
      }
      final bool isMandatory = result.decision == AppUpdateDecision.mandatory;
      final String? candidateTag = result.manifest?.displayVersion;
      final bool suppressedByDismiss =
          !manual &&
          !isMandatory &&
          dismissedTag != null &&
          dismissedTag == candidateTag;

      state = state.copyWith(
        status: AppUpdateCheckStatus.updateAvailable,
        installed: result.installed,
        pendingResult: result,
        latestCheckedManifest: result.manifest,
        lastCheckedAt: now,
        dialogVisible: manual || !suppressedByDismiss,
      );
      return result;
    } on AppUpdateException catch (error) {
      if (!mounted) return null;
      state = state.copyWith(
        status: AppUpdateCheckStatus.error,
        errorMessage: error.message,
      );
      return null;
    } on Object {
      if (!mounted) return null;
      state = state.copyWith(
        status: AppUpdateCheckStatus.error,
        errorMessage: 'Could not check for updates.',
      );
      return null;
    }
  }

  void showPendingDialog() {
    if (state.pendingResult == null) return;
    state = state.copyWith(dialogVisible: true);
  }

  Future<void> dismissDialog() async {
    final String? tag = state.pendingResult?.manifest?.displayVersion;
    final bool mandatory =
        state.pendingResult?.decision == AppUpdateDecision.mandatory;
    if (mandatory) return;
    state = state.copyWith(dialogVisible: false);
    if (persistPreferences && tag != null) {
      await AppUpdatePreferences.setDismissedTag(tag);
    }
  }
}

final StateNotifierProvider<AppUpdateController, AppUpdateControllerState>
appUpdateControllerProvider =
    StateNotifierProvider<AppUpdateController, AppUpdateControllerState>((ref) {
      final AppUpdateService service = ref.watch(appUpdateServiceProvider);
      final AppUpdateConfig config = ref.watch(appUpdateConfigProvider);
      return AppUpdateController(service: service, config: config);
    });

/// Hosts startup update checks and renders the update dialog above routes.
class AppUpdateHost extends ConsumerStatefulWidget {
  const AppUpdateHost({required this.child, super.key});

  final Widget child;

  @override
  ConsumerState<AppUpdateHost> createState() => _AppUpdateHostState();
}

class _AppUpdateHostState extends ConsumerState<AppUpdateHost> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(
        ref.read(appUpdateControllerProvider.notifier).initAndMaybeAutoCheck(),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final AppUpdateControllerState updateState = ref.watch(
      appUpdateControllerProvider,
    );
    final AppUpdateCheckResult? result = updateState.pendingResult;
    final AppUpdateManifest? manifest = result?.manifest;
    if (!updateState.dialogVisible || result == null || manifest == null) {
      return widget.child;
    }
    final bool mandatory = result.decision == AppUpdateDecision.mandatory;
    final AppUpdateService service = ref.read(appUpdateServiceProvider);
    final AppUpdateController controller = ref.read(
      appUpdateControllerProvider.notifier,
    );

    return Stack(
      children: <Widget>[
        widget.child,
        Positioned.fill(
          child: ModalBarrier(
            dismissible: !mandatory,
            onDismiss: mandatory ? null : controller.dismissDialog,
            color: Colors.black54,
          ),
        ),
        Positioned.fill(
          child: SafeArea(
            child: Center(
              child: AppUpdateDialog(
                key: ValueKey<String>(
                  '${manifest.displayVersion}_${manifest.sha256}',
                ),
                manifest: manifest,
                installedInfo: result.installed,
                mandatory: mandatory,
                service: service,
                onDismiss: () {
                  unawaited(controller.dismissDialog());
                },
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
  verifying,
  installing,
  permissionRequired,
  readyToInstall,
  installCancelled,
  error,
}

class AppUpdateDialog extends StatefulWidget {
  const AppUpdateDialog({
    required this.manifest,
    required this.mandatory,
    required this.service,
    required this.onDismiss,
    this.installedInfo,
    super.key,
  });

  final AppUpdateManifest manifest;
  final InstalledAppInfo? installedInfo;
  final bool mandatory;
  final AppUpdateService service;
  final VoidCallback onDismiss;

  @override
  State<AppUpdateDialog> createState() => _AppUpdateDialogState();
}

class _AppUpdateDialogState extends State<AppUpdateDialog>
    with WidgetsBindingObserver {
  _UpdateDialogPhase _phase = _UpdateDialogPhase.prompt;
  int _receivedBytes = 0;
  int? _totalBytes;
  String? _error;
  File? _apk;
  AppUpdateCancelToken? _cancelToken;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    _cancelToken?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed || !mounted) return;
    if (_phase == _UpdateDialogPhase.permissionRequired && _apk != null) {
      unawaited(_recheckPermissionOnResume());
    } else if (_phase == _UpdateDialogPhase.readyToInstall &&
        !widget.mandatory) {
      unawaited(_recheckInstallResultOnResume());
    }
  }

  Future<void> _recheckPermissionOnResume() async {
    try {
      final bool granted = await widget.service.canRequestPackageInstalls();
      if (!mounted || _phase != _UpdateDialogPhase.permissionRequired) return;
      if (granted) {
        await _launchInstaller();
      }
    } on Object {
      // Keep the manual Retry button available if checking fails.
    }
  }

  Future<void> _recheckInstallResultOnResume() async {
    try {
      final InstalledAppInfo current = await widget.service
          .resolveInstalledInfo();
      if (!mounted || _phase != _UpdateDialogPhase.readyToInstall) return;
      final InstalledAppInfo? previous = widget.installedInfo;
      if (previous != null && current.versionCode > previous.versionCode) {
        widget.onDismiss();
        return;
      }
      setState(() => _phase = _UpdateDialogPhase.installCancelled);
    } on Object {
      if (!mounted) return;
      setState(() => _phase = _UpdateDialogPhase.installCancelled);
    }
  }

  Future<void> _startUpdate() async {
    final AppUpdateCancelToken token = AppUpdateCancelToken();
    _cancelToken = token;
    setState(() {
      _phase = _UpdateDialogPhase.downloading;
      _receivedBytes = 0;
      _totalBytes = widget.manifest.sizeBytes;
      _error = null;
      _apk = null;
    });
    try {
      final File apk = await widget.service.downloadAndVerify(
        manifest: widget.manifest,
        installedInfo: widget.installedInfo,
        cancelToken: token,
        onProgress: (int received, int? total) {
          if (!mounted) return;
          final int? effectiveTotal = total ?? widget.manifest.sizeBytes;
          final bool finishedTransfer =
              effectiveTotal != null &&
              effectiveTotal > 0 &&
              received >= effectiveTotal;
          setState(() {
            _receivedBytes = received;
            _totalBytes = effectiveTotal;
            if (finishedTransfer && _phase == _UpdateDialogPhase.downloading) {
              _phase = _UpdateDialogPhase.verifying;
            }
          });
        },
      );
      if (!mounted) return;
      _cancelToken = null;
      _apk = apk;
      await _launchInstaller();
    } on AppUpdateCancelledException {
      _cancelToken = null;
      if (!mounted) return;
      setState(() {
        _phase = _UpdateDialogPhase.prompt;
        _error = null;
      });
    } on Object catch (error) {
      _cancelToken = null;
      _showError(error);
    }
  }

  void _cancelDownload() {
    _cancelToken?.cancel();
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
          setState(() => _phase = _UpdateDialogPhase.readyToInstall);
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
    if (_apk != null && _apk!.existsSync()) {
      unawaited(_launchInstaller());
    } else {
      _apk = null;
      unawaited(_startUpdate());
    }
  }

  static String _formatBytes(int bytes) {
    if (bytes >= 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    return '${(bytes / 1024).ceil()} KB';
  }

  static String _excerptNotes(String notes) {
    final String trimmed = notes.trim();
    if (trimmed.length <= 400) return trimmed;
    return '${trimmed.substring(0, 397)}...';
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final AppUpdateManifest manifest = widget.manifest;
    final String? notes = manifest.releaseNotes;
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
                  : 'A new version of Ateno is ready to install.',
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: <Widget>[
                Text(
                  manifest.displayVersion,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (manifest.sizeBytes != null)
                  Text(
                    '· ${_formatBytes(manifest.sizeBytes!)}',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                if (manifest.prerelease)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.secondaryContainer,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      'Prerelease',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: theme.colorScheme.onSecondaryContainer,
                      ),
                    ),
                  ),
              ],
            ),
            if (notes != null) ...<Widget>[
              const SizedBox(height: 12),
              Text('Release notes', style: theme.textTheme.titleSmall),
              const SizedBox(height: 4),
              Text(_excerptNotes(notes)),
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
      case _UpdateDialogPhase.verifying:
        return const <Widget>[
          LinearProgressIndicator(),
          SizedBox(height: 8),
          Text('Verifying SHA-256 checksum and APK signature…'),
        ];
      case _UpdateDialogPhase.installing:
        return const <Widget>[
          LinearProgressIndicator(),
          SizedBox(height: 8),
          Text('Starting Android installer…'),
        ];
      case _UpdateDialogPhase.permissionRequired:
        return const <Widget>[
          Text(
            'Android needs permission to install unknown apps from Ateno. '
            'Open settings, enable "Allow from this source", then return here.',
          ),
        ];
      case _UpdateDialogPhase.readyToInstall:
        return const <Widget>[
          Text(
            'Confirm the Android installer prompt to finish updating Ateno.',
          ),
        ];
      case _UpdateDialogPhase.installCancelled:
        return const <Widget>[
          Text('Installation was canceled or did not complete.'),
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
      return 'Downloading… $percent% '
          '(${_formatBytes(_receivedBytes)} / ${_formatBytes(total)})';
    }
    return 'Downloading… ${_formatBytes(_receivedBytes)}';
  }

  List<Widget> _buildActions() {
    final bool mandatory = widget.mandatory;
    switch (_phase) {
      case _UpdateDialogPhase.prompt:
        return <Widget>[
          if (!mandatory)
            TextButton(onPressed: widget.onDismiss, child: const Text('Later')),
          FilledButton(
            onPressed: _startUpdate,
            child: const Text('Update now'),
          ),
        ];
      case _UpdateDialogPhase.downloading:
        return <Widget>[
          TextButton(onPressed: _cancelDownload, child: const Text('Cancel')),
        ];
      case _UpdateDialogPhase.verifying:
      case _UpdateDialogPhase.installing:
        return const <Widget>[];
      case _UpdateDialogPhase.permissionRequired:
        return <Widget>[
          if (!mandatory)
            TextButton(onPressed: widget.onDismiss, child: const Text('Later')),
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
          if (!mandatory)
            TextButton(onPressed: widget.onDismiss, child: const Text('Close')),
          FilledButton(
            onPressed: _launchInstaller,
            child: const Text('Install update'),
          ),
        ];
      case _UpdateDialogPhase.installCancelled:
        return <Widget>[
          if (!mandatory)
            TextButton(onPressed: widget.onDismiss, child: const Text('Later')),
          FilledButton(
            onPressed: _launchInstaller,
            child: const Text('Install again'),
          ),
        ];
      case _UpdateDialogPhase.error:
        return <Widget>[
          if (!mandatory)
            TextButton(onPressed: widget.onDismiss, child: const Text('Later')),
          FilledButton(onPressed: _retry, child: const Text('Retry')),
        ];
    }
  }
}
