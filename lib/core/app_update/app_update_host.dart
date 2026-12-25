import 'dart:async';
import 'dart:io';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app_update.dart';

enum AppUpdateCheckStatus { idle, checking, upToDate, updateAvailable, error }

enum AppUpdatePhase {
  prompt,
  downloading,
  verifying,
  installing,
  permissionRequired,
  readyToInstall,
  installCancelled,
  error,
}

class AppUpdateControllerState {
  const AppUpdateControllerState({
    this.status = AppUpdateCheckStatus.idle,
    this.phase = AppUpdatePhase.prompt,
    this.includePrereleases = true,
    this.installed,
    this.pendingResult,
    this.latestCheckedManifest,
    this.lastCheckedAt,
    this.errorMessage,
    this.dialogVisible = false,
    this.receivedBytes = 0,
    this.totalBytes,
    this.downloadedApk,
    this.downloadError,
  });

  final AppUpdateCheckStatus status;
  final AppUpdatePhase phase;
  final bool includePrereleases;
  final InstalledAppInfo? installed;
  final AppUpdateCheckResult? pendingResult;
  final AppUpdateManifest? latestCheckedManifest;
  final DateTime? lastCheckedAt;
  final String? errorMessage;
  final bool dialogVisible;
  final int receivedBytes;
  final int? totalBytes;
  final File? downloadedApk;
  final String? downloadError;

  bool get isDownloadingOrVerifying =>
      phase == AppUpdatePhase.downloading || phase == AppUpdatePhase.verifying;

  bool get hasActiveUpdateFlow =>
      pendingResult != null &&
      phase != AppUpdatePhase.prompt &&
      phase != AppUpdatePhase.error;

  AppUpdateControllerState copyWith({
    AppUpdateCheckStatus? status,
    AppUpdatePhase? phase,
    bool? includePrereleases,
    InstalledAppInfo? installed,
    AppUpdateCheckResult? pendingResult,
    bool clearPendingResult = false,
    AppUpdateManifest? latestCheckedManifest,
    DateTime? lastCheckedAt,
    String? errorMessage,
    bool clearError = false,
    bool? dialogVisible,
    int? receivedBytes,
    int? totalBytes,
    bool clearTotalBytes = false,
    File? downloadedApk,
    bool clearDownloadedApk = false,
    String? downloadError,
    bool clearDownloadError = false,
  }) {
    return AppUpdateControllerState(
      status: status ?? this.status,
      phase: phase ?? this.phase,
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
      receivedBytes: receivedBytes ?? this.receivedBytes,
      totalBytes: clearTotalBytes ? null : (totalBytes ?? this.totalBytes),
      downloadedApk: clearDownloadedApk
          ? null
          : (downloadedApk ?? this.downloadedApk),
      downloadError: clearDownloadError
          ? null
          : (downloadError ?? this.downloadError),
    );
  }
}

class AppUpdateController extends StateNotifier<AppUpdateControllerState>
    with WidgetsBindingObserver {
  AppUpdateController({
    required this.service,
    required this.config,
    this.clock = DateTime.now,
    this.persistPreferences = true,
  }) : super(const AppUpdateControllerState()) {
    WidgetsBinding.instance.addObserver(this);
    service.setBackgroundListeners(
      onStateChanged: _handleBackgroundStateChanged,
      onOpenUpdateRequested: () {
        unawaited(
          syncBackgroundDownload(
            autoOpenIfCompleted: true,
            forceShowDialog: true,
          ),
        );
      },
    );
  }

  final AppUpdateService service;
  final AppUpdateConfig config;
  final AppUpdateClock clock;
  final bool persistPreferences;
  bool _initialized = false;
  AppUpdateCancelToken? _cancelToken;
  String? _completingPath;

  @override
  void dispose() {
    service.setBackgroundListeners(
      onStateChanged: null,
      onOpenUpdateRequested: null,
    );
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed || !mounted) return;
    if (service.supportsBackgroundDownload) {
      unawaited(syncBackgroundDownload(autoOpenIfCompleted: true));
    }
    if (this.state.phase == AppUpdatePhase.permissionRequired &&
        this.state.downloadedApk != null) {
      unawaited(_recheckPermissionOnResume());
    } else if (this.state.phase == AppUpdatePhase.readyToInstall &&
        !(this.state.pendingResult?.decision == AppUpdateDecision.mandatory)) {
      unawaited(_recheckInstallResultOnResume());
    }
  }

  Future<void> _recheckPermissionOnResume() async {
    try {
      final bool granted = await service.canRequestPackageInstalls();
      if (!mounted || state.phase != AppUpdatePhase.permissionRequired) return;
      if (granted) {
        await launchInstaller();
      }
    } on Object {
      // Keep the manual Try again button available if checking fails.
    }
  }

  Future<void> _recheckInstallResultOnResume() async {
    try {
      final InstalledAppInfo current = await service.resolveInstalledInfo();
      if (!mounted || state.phase != AppUpdatePhase.readyToInstall) return;
      final InstalledAppInfo? previous = state.pendingResult?.installed;
      if (previous != null && current.versionCode > previous.versionCode) {
        await service.clearBackgroundDownloadStatus();
        if (!mounted) return;
        state = state.copyWith(
          status: AppUpdateCheckStatus.upToDate,
          phase: AppUpdatePhase.prompt,
          installed: current,
          dialogVisible: false,
          clearPendingResult: true,
          clearDownloadedApk: true,
          clearDownloadError: true,
        );
        return;
      }
      state = state.copyWith(phase: AppUpdatePhase.installCancelled);
    } on Object {
      if (!mounted) return;
      state = state.copyWith(phase: AppUpdatePhase.installCancelled);
    }
  }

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

    if (service.supportsBackgroundDownload) {
      await syncBackgroundDownload(autoOpenIfCompleted: true);
      if (!mounted) return;
      if (state.hasActiveUpdateFlow) {
        return;
      }
    }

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
    if (state.hasActiveUpdateFlow) {
      if (manual) {
        showPendingDialog();
      }
      return state.pendingResult;
    }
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
          phase: AppUpdatePhase.prompt,
          installed: result.installed,
          latestCheckedManifest: result.manifest,
          lastCheckedAt: now,
          clearPendingResult: true,
          clearDownloadedApk: true,
          clearDownloadError: true,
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
        phase: AppUpdatePhase.prompt,
        installed: result.installed,
        pendingResult: result,
        latestCheckedManifest: result.manifest,
        lastCheckedAt: now,
        clearDownloadedApk: true,
        clearDownloadError: true,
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

  Future<void> syncBackgroundDownload({
    bool autoOpenIfCompleted = false,
    bool forceShowDialog = false,
  }) async {
    if (!service.supportsBackgroundDownload) return;
    try {
      final BackgroundDownloadState? bg = await service
          .getBackgroundDownloadStatus();
      if (!mounted || bg == null) return;
      await _applyBackgroundState(
        bg,
        autoOpenIfCompleted: autoOpenIfCompleted,
        forceShowDialog: forceShowDialog,
      );
    } on Object {
      // Background state sync must not produce spurious startup errors.
    }
  }

  void _handleBackgroundStateChanged(BackgroundDownloadState bg) {
    if (!mounted) return;
    unawaited(_applyBackgroundState(bg, autoOpenIfCompleted: true));
  }

  Future<void> _applyBackgroundState(
    BackgroundDownloadState bg, {
    required bool autoOpenIfCompleted,
    bool forceShowDialog = false,
  }) async {
    if (!mounted) return;
    switch (bg.status) {
      case BackgroundDownloadStatus.idle:
        return;
      case BackgroundDownloadStatus.downloading:
        _ensurePendingManifestFromBackground(bg);
        state = state.copyWith(
          status: AppUpdateCheckStatus.updateAvailable,
          phase: AppUpdatePhase.downloading,
          receivedBytes: bg.receivedBytes,
          totalBytes: bg.totalBytes ?? state.pendingResult?.manifest?.sizeBytes,
          clearDownloadError: true,
          dialogVisible: forceShowDialog ? true : state.dialogVisible,
        );
      case BackgroundDownloadStatus.verifying:
        _ensurePendingManifestFromBackground(bg);
        state = state.copyWith(
          status: AppUpdateCheckStatus.updateAvailable,
          phase: AppUpdatePhase.verifying,
          receivedBytes: bg.receivedBytes,
          totalBytes: bg.totalBytes ?? state.pendingResult?.manifest?.sizeBytes,
          clearDownloadError: true,
          dialogVisible: forceShowDialog ? true : state.dialogVisible,
        );
      case BackgroundDownloadStatus.completed:
        final String? path = bg.destinationPath;
        if (path == null || path.isEmpty) return;
        if (_completingPath == path &&
            (state.phase == AppUpdatePhase.installing ||
                state.phase == AppUpdatePhase.permissionRequired ||
                state.phase == AppUpdatePhase.readyToInstall)) {
          if (forceShowDialog) {
            state = state.copyWith(dialogVisible: true);
          }
          return;
        }
        final File apk = File(path);
        if (!apk.existsSync()) {
          await service.clearBackgroundDownloadStatus();
          if (!mounted) return;
          if (state.phase == AppUpdatePhase.downloading ||
              state.phase == AppUpdatePhase.verifying) {
            state = state.copyWith(
              phase: AppUpdatePhase.prompt,
              clearDownloadedApk: true,
            );
          }
          return;
        }
        _ensurePendingManifestFromBackground(bg);
        final AppUpdateManifest? manifest = state.pendingResult?.manifest;
        if (manifest == null) return;

        // If the completed APK is for an already-installed versionCode, clear stale state.
        final InstalledAppInfo installed =
            state.installed ?? await service.resolveInstalledInfo();
        _completingPath = path;
        try {
          final File verified = await service.verifyDownloadedApkArchive(
            apkFile: apk,
            manifest: manifest,
            installedInfo: installed,
          );
          if (!mounted) return;
          state = state.copyWith(
            status: AppUpdateCheckStatus.updateAvailable,
            downloadedApk: verified,
            clearDownloadError: true,
            dialogVisible: autoOpenIfCompleted || forceShowDialog
                ? true
                : state.dialogVisible,
          );
          if (autoOpenIfCompleted || forceShowDialog) {
            await launchInstaller();
          }
        } on Object catch (error) {
          _completingPath = null;
          await service.clearBackgroundDownloadStatus();
          if (!mounted) return;
          state = state.copyWith(
            phase: AppUpdatePhase.error,
            clearDownloadedApk: true,
            downloadError: error is AppUpdateException
                ? error.message
                : 'Update verification failed. Please try again.',
            dialogVisible: true,
          );
        }
      case BackgroundDownloadStatus.cancelled:
        _completingPath = null;
        if (state.phase == AppUpdatePhase.downloading ||
            state.phase == AppUpdatePhase.verifying) {
          state = state.copyWith(
            phase: AppUpdatePhase.prompt,
            receivedBytes: 0,
            clearDownloadedApk: true,
            clearDownloadError: true,
          );
        }
      case BackgroundDownloadStatus.error:
        _completingPath = null;
        if (state.phase == AppUpdatePhase.downloading ||
            state.phase == AppUpdatePhase.verifying ||
            forceShowDialog) {
          state = state.copyWith(
            status: AppUpdateCheckStatus.updateAvailable,
            phase: AppUpdatePhase.error,
            downloadError:
                bg.errorMessage ?? 'Update failed. Please try again.',
            dialogVisible: forceShowDialog ? true : state.dialogVisible,
          );
        }
    }
  }

  void _ensurePendingManifestFromBackground(BackgroundDownloadState bg) {
    if (state.pendingResult?.manifest != null) return;
    final String? rawUrl = bg.url;
    final String? sha = bg.expectedSha256;
    if (rawUrl == null || sha == null || sha.isEmpty) return;
    final Uri? parsedUri = Uri.tryParse(rawUrl);
    if (parsedUri == null || !isAllowedAppUpdateUri(parsedUri)) return;
    final InstalledAppInfo installed =
        state.installed ??
        const InstalledAppInfo(
          packageName: 'com.ateno.app',
          versionName: '1.0.0',
          versionCode: 1,
        );
    final int nextCode = installed.versionCode + 1;
    final AppUpdateManifest manifest = AppUpdateManifest(
      versionCode: nextCode,
      versionName: bg.displayVersion ?? 'Update',
      apkUrl: parsedUri,
      sha256: sha,
      tagName: bg.tagName ?? bg.displayVersion,
      sizeBytes: bg.totalBytes,
      hasExplicitVersionCode: false,
    );
    state = state.copyWith(
      status: AppUpdateCheckStatus.updateAvailable,
      pendingResult: AppUpdateCheckResult(
        installed: installed,
        decision: AppUpdateDecision.optional,
        manifest: manifest,
      ),
      latestCheckedManifest: state.latestCheckedManifest ?? manifest,
    );
  }

  Future<void> startUpdate() async {
    final AppUpdateCheckResult? pending = state.pendingResult;
    final AppUpdateManifest? manifest = pending?.manifest;
    if (pending == null || manifest == null) return;
    if (state.phase == AppUpdatePhase.downloading ||
        state.phase == AppUpdatePhase.verifying) {
      return;
    }

    _completingPath = null;
    state = state.copyWith(
      phase: AppUpdatePhase.downloading,
      receivedBytes: 0,
      totalBytes: manifest.sizeBytes,
      clearDownloadedApk: true,
      clearDownloadError: true,
    );

    if (service.supportsBackgroundDownload) {
      try {
        await service.startBackgroundDownload(
          manifest: manifest,
          installedInfo: pending.installed,
        );
      } on Object catch (error) {
        if (!mounted) return;
        state = state.copyWith(
          phase: AppUpdatePhase.error,
          downloadError: error is AppUpdateException
              ? error.message
              : 'Could not start background download.',
        );
      }
      return;
    }

    final AppUpdateCancelToken token = AppUpdateCancelToken();
    _cancelToken = token;
    try {
      final File apk = await service.downloadAndVerify(
        manifest: manifest,
        installedInfo: pending.installed,
        cancelToken: token,
        onProgress: (int received, int? total) {
          if (!mounted) return;
          final int? effectiveTotal = total ?? manifest.sizeBytes;
          final bool finishedTransfer =
              effectiveTotal != null &&
              effectiveTotal > 0 &&
              received >= effectiveTotal;
          state = state.copyWith(
            phase: finishedTransfer && state.phase == AppUpdatePhase.downloading
                ? AppUpdatePhase.verifying
                : state.phase,
            receivedBytes: received,
            totalBytes: effectiveTotal,
          );
        },
      );
      if (!mounted) return;
      _cancelToken = null;
      state = state.copyWith(downloadedApk: apk, clearDownloadError: true);
      await launchInstaller();
    } on AppUpdateCancelledException {
      _cancelToken = null;
      if (!mounted) return;
      state = state.copyWith(
        phase: AppUpdatePhase.prompt,
        receivedBytes: 0,
        clearDownloadError: true,
      );
    } on Object catch (error) {
      _cancelToken = null;
      if (!mounted) return;
      state = state.copyWith(
        phase: AppUpdatePhase.error,
        downloadError: error is AppUpdateException
            ? error.message
            : 'Update failed. Please try again.',
      );
    }
  }

  Future<void> cancelDownload() async {
    _cancelToken?.cancel();
    _cancelToken = null;
    if (service.supportsBackgroundDownload) {
      await service.cancelBackgroundDownload();
    }
    if (!mounted) return;
    state = state.copyWith(
      phase: AppUpdatePhase.prompt,
      receivedBytes: 0,
      clearDownloadedApk: true,
      clearDownloadError: true,
    );
  }

  Future<void> launchInstaller() async {
    final File? apk = state.downloadedApk;
    if (apk == null) return;
    state = state.copyWith(
      phase: AppUpdatePhase.installing,
      clearDownloadError: true,
    );
    try {
      final AppUpdateInstallResult result = await service.install(apk);
      if (!mounted) return;
      switch (result) {
        case AppUpdateInstallResult.permissionRequired:
          state = state.copyWith(
            phase: AppUpdatePhase.permissionRequired,
            dialogVisible: true,
          );
        case AppUpdateInstallResult.installLaunched:
          state = state.copyWith(
            phase: AppUpdatePhase.readyToInstall,
            dialogVisible: true,
          );
      }
    } on Object catch (error) {
      if (!mounted) return;
      state = state.copyWith(
        phase: AppUpdatePhase.error,
        downloadError: error is AppUpdateException
            ? error.message
            : 'Update failed. Please try again.',
      );
    }
  }

  Future<void> openPermissionSettings() async {
    try {
      await service.openInstallPermissionSettings();
    } on Object catch (error) {
      if (!mounted) return;
      state = state.copyWith(
        phase: AppUpdatePhase.error,
        downloadError: error is AppUpdateException
            ? error.message
            : 'Could not open Android install permission settings.',
      );
    }
  }

  void retry() {
    final File? apk = state.downloadedApk;
    if (apk != null && apk.existsSync()) {
      unawaited(launchInstaller());
    } else {
      unawaited(startUpdate());
    }
  }

  void showPendingDialog() {
    if (state.pendingResult == null) return;
    state = state.copyWith(dialogVisible: true);
  }

  /// Hides the dialog temporarily without canceling an active download or
  /// marking the version as dismissed.
  void hideDialog() {
    final bool mandatory =
        state.pendingResult?.decision == AppUpdateDecision.mandatory;
    if (mandatory) return;
    state = state.copyWith(dialogVisible: false);
  }

  Future<void> dismissDialog() async {
    if (state.isDownloadingOrVerifying) {
      hideDialog();
      return;
    }
    final String? tag = state.pendingResult?.manifest?.displayVersion;
    final bool mandatory =
        state.pendingResult?.decision == AppUpdateDecision.mandatory;
    if (mandatory) return;
    final bool shouldClearBg =
        state.phase == AppUpdatePhase.error ||
        state.phase == AppUpdatePhase.installCancelled ||
        state.phase == AppUpdatePhase.readyToInstall ||
        state.phase == AppUpdatePhase.permissionRequired;
    state = state.copyWith(
      dialogVisible: false,
      phase: shouldClearBg ? AppUpdatePhase.prompt : state.phase,
      clearDownloadError: true,
    );
    if (shouldClearBg && service.supportsBackgroundDownload) {
      await service.clearBackgroundDownloadStatus();
    }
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
    final AppUpdateController controller = ref.read(
      appUpdateControllerProvider.notifier,
    );

    return Stack(
      children: <Widget>[
        widget.child,
        Positioned.fill(
          child: ModalBarrier(
            dismissible: !mandatory,
            onDismiss: mandatory
                ? null
                : () {
                    if (updateState.isDownloadingOrVerifying) {
                      controller.hideDialog();
                    } else {
                      unawaited(controller.dismissDialog());
                    }
                  },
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
                mandatory: mandatory,
                updateState: updateState,
                controller: controller,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class AppUpdateDialog extends StatelessWidget {
  const AppUpdateDialog({
    required this.manifest,
    required this.mandatory,
    required this.updateState,
    required this.controller,
    super.key,
  });

  final AppUpdateManifest manifest;
  final bool mandatory;
  final AppUpdateControllerState updateState;
  final AppUpdateController controller;

  static String _formatBytes(int bytes) {
    if (bytes >= 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    return '${(bytes / 1024).ceil()} KB';
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final AppUpdatePhase phase = updateState.phase;
    return AlertDialog(
      scrollable: true,
      title: Text(mandatory ? 'Update required' : 'Update available'),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text(
              mandatory
                  ? 'A new version of Ateno is required to continue.'
                  : 'A new version of Ateno is ready to install.',
            ),
            const SizedBox(height: 8),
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
              ],
            ),
            if (phase != AppUpdatePhase.prompt) ...<Widget>[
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
    switch (updateState.phase) {
      case AppUpdatePhase.prompt:
        return const <Widget>[];
      case AppUpdatePhase.downloading:
        final int? total = updateState.totalBytes ?? manifest.sizeBytes;
        final double? progress = total != null && total > 0
            ? (updateState.receivedBytes / total).clamp(0.0, 1.0).toDouble()
            : null;
        return <Widget>[
          LinearProgressIndicator(value: progress),
          const SizedBox(height: 8),
          Text(_downloadLabel(total)),
        ];
      case AppUpdatePhase.verifying:
        return const <Widget>[
          LinearProgressIndicator(),
          SizedBox(height: 8),
          Text('Verifying SHA-256 checksum and APK signature…'),
        ];
      case AppUpdatePhase.installing:
        return const <Widget>[
          LinearProgressIndicator(),
          SizedBox(height: 8),
          Text('Starting Android installer…'),
        ];
      case AppUpdatePhase.permissionRequired:
        return const <Widget>[
          Text(
            'Android needs permission to install unknown apps from Ateno. '
            'Open settings, enable "Allow from this source", then return here.',
          ),
        ];
      case AppUpdatePhase.readyToInstall:
        return const <Widget>[
          Text(
            'Confirm the Android installer prompt to finish updating Ateno.',
          ),
        ];
      case AppUpdatePhase.installCancelled:
        return const <Widget>[
          Text('Installation was canceled or did not complete.'),
        ];
      case AppUpdatePhase.error:
        return <Widget>[
          Text(
            updateState.downloadError ?? 'Update failed. Please try again.',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.error,
            ),
          ),
        ];
    }
  }

  String _downloadLabel(int? total) {
    if (total != null && total > 0) {
      final int percent = ((updateState.receivedBytes / total) * 100)
          .clamp(0, 100)
          .round();
      return 'Downloading… $percent% '
          '(${_formatBytes(updateState.receivedBytes)} / ${_formatBytes(total)})';
    }
    return 'Downloading… ${_formatBytes(updateState.receivedBytes)}';
  }

  List<Widget> _buildActions() {
    switch (updateState.phase) {
      case AppUpdatePhase.prompt:
        return <Widget>[
          if (!mandatory)
            TextButton(
              onPressed: () => unawaited(controller.dismissDialog()),
              child: const Text('Later'),
            ),
          FilledButton(
            onPressed: () => unawaited(controller.startUpdate()),
            child: const Text('Update'),
          ),
        ];
      case AppUpdatePhase.downloading:
        return <Widget>[
          if (!mandatory)
            TextButton(
              onPressed: controller.hideDialog,
              child: const Text('Hide'),
            ),
          TextButton(
            onPressed: () => unawaited(controller.cancelDownload()),
            child: const Text('Cancel'),
          ),
        ];
      case AppUpdatePhase.verifying:
      case AppUpdatePhase.installing:
        return <Widget>[
          if (!mandatory)
            TextButton(
              onPressed: controller.hideDialog,
              child: const Text('Hide'),
            ),
        ];
      case AppUpdatePhase.permissionRequired:
        return <Widget>[
          if (!mandatory)
            TextButton(
              onPressed: () => unawaited(controller.dismissDialog()),
              child: const Text('Later'),
            ),
          OutlinedButton(
            onPressed: () => unawaited(controller.openPermissionSettings()),
            child: const Text('Open settings'),
          ),
          FilledButton(
            onPressed: () => unawaited(controller.launchInstaller()),
            child: const Text('Try again'),
          ),
        ];
      case AppUpdatePhase.readyToInstall:
      case AppUpdatePhase.installCancelled:
        return <Widget>[
          if (!mandatory)
            TextButton(
              onPressed: () => unawaited(controller.dismissDialog()),
              child: const Text('Later'),
            ),
          FilledButton(
            onPressed: () => unawaited(controller.launchInstaller()),
            child: const Text('Install again'),
          ),
        ];
      case AppUpdatePhase.error:
        return <Widget>[
          if (!mandatory)
            TextButton(
              onPressed: () => unawaited(controller.dismissDialog()),
              child: const Text('Later'),
            ),
          FilledButton(onPressed: controller.retry, child: const Text('Retry')),
        ];
    }
  }
}
