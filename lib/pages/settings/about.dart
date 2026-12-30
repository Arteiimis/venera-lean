part of 'settings_page.dart';

class AboutSettings extends StatelessWidget {
  const AboutSettings({super.key});

  @override
  Widget build(BuildContext context) {
    final category = SettingsRegistry.categoryById['about']!;
    final builders = <String, SettingsEntryBuilder>{
      'about.checkUpdate': (context, entry) => ListenableBuilder(
        listenable: BackgroundTasks.instance,
        builder: (context, _) {
          final task = BackgroundTasks.instance.latest('app-update-check');
          final hasUpdate =
              task?.status == BackgroundTaskStatus.completed &&
              task?.onOpenResult != null;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SettingsActionTile(
                title: entry.titleKey.tl,
                subtitle: hasUpdate ? 'New version available'.tl : null,
                actionLabel: task?.isRunning == true
                    ? 'Checking'
                    : hasUpdate
                    ? 'View update'
                    : 'Check',
                onAction: hasUpdate
                    ? task!.onOpenResult!
                    : () => checkUpdateUi(),
              ),
              if (!hasUpdate)
                const TaskStatusText(
                  taskKey: 'app-update-check',
                ).paddingLeft(16),
            ],
          );
        },
      ),
      'about.checkUpdateOnStart': (context, entry) => SettingsSwitchTile(
        title: entry.titleKey.tl,
        subtitle: entry.subtitleKey?.tl,
        binding: _entryBinding(entry),
      ),
      'about.projectNotice': (context, entry) => SettingsNavigationTile(
        title: entry.titleKey.tl,
        icon: Icons.info_outline,
        onTap: () => showProjectNotice(context),
      ),
      'about.github': (context, entry) => SettingsNavigationTile(
        title: entry.titleKey.tl,
        onTap: () => launchUrlString(appUpdateRepoUrl),
      ),
    };
    return SettingsCategoryView(
      category: category,
      builders: builders,
      leadingSlivers: [
        SizedBox(
          height: 112,
          width: double.infinity,
          child: Center(
            child: Container(
              width: 112,
              height: 112,
              decoration: BoxDecoration(borderRadius: AppRadius.xlAll),
              clipBehavior: Clip.antiAlias,
              child: const Image(
                image: AssetImage('assets/app_icon.png'),
                filterQuality: FilterQuality.medium,
              ),
            ),
          ),
        ).paddingTop(16).toSliver(),
        SliverToBoxAdapter(
          child: Column(
            children: [
              const SizedBox(height: 8),
              Text("V${App.version}", style: AppText.titleMd),
              Text(
                'Venera Lean is a free and open-source comic reader.'.tl,
                textAlign: TextAlign.center,
                style: AppText.bodyMd.copyWith(
                  color: Theme.of(context).colorScheme.textSecondary,
                ),
              ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ],
    );
  }
}

Future<LatestRelease?> checkUpdate() async {
  final res = await AppDio().get<Map<String, dynamic>>(
    appUpdateReleasesApiUrl,
    options: Options(
      headers: {"Accept": "application/vnd.github+json", "cache-time": "no"},
      responseType: ResponseType.json,
      validateStatus: (status) => status != null && status < 500,
    ),
  );
  if (res.statusCode == 404) {
    throw const NoPublishedReleaseException();
  }
  if (res.statusCode != 200 || res.data == null) {
    throw StateError('Release request failed: ${res.statusCode}');
  }
  return LatestRelease.fromJson(res.data!);
}

Future<LatestRelease?> startAppUpdateCheck({
  Future<LatestRelease?> Function()? fetch,
}) => BackgroundTasks.instance.run<LatestRelease?>(
  'app-update-check',
  "Check for updates".tl,
  (task) async {
    final LatestRelease? fetched;
    try {
      fetched = await (fetch ?? checkUpdate)();
    } on NoPublishedReleaseException {
      task.update(message: "No new version available".tl);
      return null;
    }
    if (fetched == null) {
      throw const FormatException('Invalid release response');
    }
    // Promoted alias: the analyzer does not promote `fetched` inside the
    // onOpenResult closure because it is assigned in a try block.
    final release = fetched;
    if (isNewerAppVersion(release.version, App.version)) {
      task.update(message: '${release.title} (${release.version})');
      task.resultLabel = "View update".tl;
      task.onOpenResult = () => showAppUpdateDialog(release);
    } else {
      task.update(message: "No new version available".tl);
    }
    return release;
  },
);

bool _appUpdateDialogOpen = false;

Future<void> showAppUpdateDialog(LatestRelease release) async {
  if (_appUpdateDialogOpen) return;
  _appUpdateDialogOpen = true;
  try {
    await showAppDialog<void>(
      context: App.rootContext,
      builder: (_) => _AppUpdateDialog(release: release),
    );
  } finally {
    _appUpdateDialogOpen = false;
  }
}

Future<void> checkUpdateUi([
  bool showMessageIfNoUpdate = true,
  bool delay = false,
]) async {
  final future = startAppUpdateCheck();
  if (showMessageIfNoUpdate) {
    // Closing/minimizing this dialog never cancels the owned job.
    unawaited(
      showBackgroundTask(
        App.rootContext,
        BackgroundTasks.instance.latest('app-update-check')!,
        openResultOnCompletion: true,
      ),
    );
  }
  try {
    final release = await future;
    // Startup notifies separately; manual checks open results only while their
    // progress dialog is visible, keeping dismissed checks in the task center.
    if (!showMessageIfNoUpdate &&
        release != null &&
        isNewerAppVersion(release.version, App.version)) {
      if (delay) await Future<void>.delayed(const Duration(seconds: 2));
      showAppUpdateDialog(release);
    }
  } catch (error, stack) {
    Log.error('Check Update', error, stack);
  }
}
