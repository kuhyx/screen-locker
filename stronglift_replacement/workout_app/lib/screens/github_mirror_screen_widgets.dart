// Status badge, token field and the device-code dialog.
//
// `part` file: these widgets are library-private and stay that way.
// See history_screen_charts.dart for the full reasoning.
part of 'github_mirror_screen.dart';

class _SyncStatusBadge extends StatelessWidget {
  const _SyncStatusBadge({required this.spoken, required this.kind});

  final String spoken;
  final _SyncStatusKind kind;

  @override
  Widget build(BuildContext context) {
    // textgate: the status sentence is spoken only; the pill shows the
    // state glyph in the state colour.
    return Semantics(
      label: spoken,
      excludeSemantics: true,
      child: Align(
        alignment: Alignment.centerLeft,
        child: switch (kind) {
          _SyncStatusKind.pending => const SizedBox.square(
            dimension: 14,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          _SyncStatusKind.success => AppPill.icon(
            Icons.check_circle,
            label: spoken,
            tone: AppPillTone.success,
          ),
          _SyncStatusKind.error => AppPill.icon(
            Icons.error,
            label: spoken,
            tone: AppPillTone.danger,
          ),
        },
      ),
    );
  }
}

/// One word for what went wrong, then the live detail.
class _SyncProblem extends StatelessWidget {
  const _SyncProblem({required this.word, this.detail});

  final String word;
  final String? detail;

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.error;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            word,
            style: TextStyle(color: color, fontWeight: FontWeight.bold),
          ),
          if (detail != null) SelectableText(detail!),
        ],
      ),
    );
  }
}

class _SyncTokenField extends StatelessWidget {
  const _SyncTokenField({required this.controller, required this.onSave});

  final TextEditingController controller;
  final VoidCallback onSave;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: TextField(
            controller: controller,
            obscureText: true,
            decoration: const InputDecoration(
              prefixIcon: Icon(Icons.vpn_key, semanticLabel: 'GitHub PAT'),
            ),
          ),
        ),
        const SizedBox(width: 8),
        OutlinedButton(
          onPressed: onSave,
          child: const Icon(Icons.save, semanticLabel: 'Save'),
        ),
      ],
    );
  }
}

/// Dialog shown during the device flow: displays the user code, opens the
/// verification page, and polls until authorized -- popping the token (or
/// null if cancelled / failed).
class _DeviceCodeDialog extends StatefulWidget {
  const _DeviceCodeDialog({required this.device, required this.auth});

  final DeviceCodeResponse device;
  final GitHubDeviceAuth auth;

  @override
  State<_DeviceCodeDialog> createState() => _DeviceCodeDialogState();
}

class _DeviceCodeDialogState extends State<_DeviceCodeDialog> {
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_poll());
  }

  Future<void> _poll() async {
    try {
      final token = await widget.auth.pollForToken(widget.device);
      if (mounted) Navigator.of(context).pop(token);
    } on Exception catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  Future<void> _openPage() async {
    await Clipboard.setData(ClipboardData(text: widget.device.userCode));
    await launchUrl(
      Uri.parse(widget.device.verificationUri),
      mode: LaunchMode.externalApplication,
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return AlertDialog(
      // Was "Authorize on GitHub" / "Enter this code on GitHub:" /
      // "Waiting for authorization…": key glyph, the code, a spinner.
      title: Icon(
        Icons.vpn_key,
        color: colorScheme.onSurface,
        semanticLabel: 'Authorize on GitHub',
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SelectableText(
            widget.device.userCode,
            style: TextStyle(
              color: colorScheme.onSurface,
              fontSize: AppTextSize.title,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 16),
          if (_error == null)
            const SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                semanticsLabel: 'Waiting for authorization…',
              ),
            )
          else ...[
            Icon(
              Icons.error_outline,
              color: colorScheme.error,
              semanticLabel: _error,
            ),
            // The icon speaks the failure; this is the painted half.
            ExcludeSemantics(
              child: _SyncProblem(word: 'Failed', detail: _error),
            ),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Icon(Icons.close, semanticLabel: 'Cancel'),
        ),
        // Was "Open GitHub & copy code".
        FilledButton(
          onPressed: _openPage,
          child: const Icon(
            Icons.open_in_new,
            semanticLabel: 'Open GitHub & copy code',
          ),
        ),
      ],
    );
  }
}
