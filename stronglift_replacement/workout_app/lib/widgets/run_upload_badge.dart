/// The upload queue as an icon (and, while runs wait, a count).
library;

import 'dart:async';

import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';
import 'package:workout_app/services/run_uploader.dart';

/// The icon for a queue state; shared by the badge and its tests.
IconData uploadBadgeIcon(UploadHealth health) => switch (health) {
  UploadHealth.idle => Icons.cloud_done,
  UploadHealth.uploading => Icons.cloud_upload,
  UploadHealth.retrying => Icons.cloud_off,
  UploadHealth.notConfigured => Icons.link_off,
  UploadHealth.sandbox => Icons.cloud_queue,
};

/// Shows [uploader]'s state; a tap runs the queue again right now.
class RunUploadBadge extends StatelessWidget {
  /// Creates a badge over [uploader].
  const RunUploadBadge({required this.uploader, super.key});

  /// The queue shown.
  final RunUploader uploader;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final status = Theme.of(context).extension<AppStatusColors>()!;
    return ValueListenableBuilder<RunUploadStatus>(
      valueListenable: uploader.status,
      builder: (context, s, _) {
        final color = switch (s.health) {
          UploadHealth.idle => status.success,
          UploadHealth.uploading => scheme.primary,
          UploadHealth.retrying => status.warning,
          UploadHealth.notConfigured => scheme.error,
          UploadHealth.sandbox => scheme.onSurfaceVariant,
        };
        return AppTip(
          word: 'Upload',
          demo: AppDemo.upload,
          child: IconButton(
            key: const Key('run_upload_badge'),
            onPressed: () => unawaited(uploader.uploadPending()),
            icon: Badge(
              isLabelVisible: s.pending > 0,
              label: Text('${s.pending}', key: const Key('run_upload_pending')),
              child: Icon(
                uploadBadgeIcon(s.health),
                color: color,
                semanticLabel: s.health.name,
              ),
            ),
          ),
        );
      },
    );
  }
}
