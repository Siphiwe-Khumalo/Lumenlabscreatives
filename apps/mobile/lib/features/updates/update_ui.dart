import 'package:material_ui/material_ui.dart';

import '../../design_system/tokens.dart';
import 'app_config.dart';
import 'installer.dart';

/// Shows a blocking screen for mandatory updates and a dismissible card for optional ones.
class UpdateGate extends StatelessWidget {
  const UpdateGate({super.key, required this.config});

  final AppConfigController config;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: config,
        builder: (context, _) {
          final u = config.update;
          if (u == null) return const SizedBox.shrink();
          if (u.mandatory) return _Required(config: config, info: u);
          if (config.dismissedOptional) return const SizedBox.shrink();
          // A pop-up each time Pingo opens (and after logging in) until they update; "Later"
          // hides it until the next launch.
          final tt = Theme.of(context).textTheme;
          if (config.updateOpen) {
            // The download/install panel, inside the pop-up (this layer sits above the app's
            // navigator, so it can't open a separate sheet).
            return Stack(children: [
              const ModalBarrier(color: Color(0x88000000), dismissible: false),
              Center(
                child: Padding(
                  padding: const EdgeInsets.all(Space.l),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 480),
                    child: Material(
                      color: context.colors.surface,
                      borderRadius: BorderRadius.circular(28),
                      elevation: 8,
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.all(Space.xl),
                        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                          _UpdateBody(config: config, info: u, onLater: config.dismiss),
                        ]),
                      ),
                    ),
                  ),
                ),
              ),
            ]);
          }
          return Stack(children: [
            const ModalBarrier(color: Color(0x88000000), dismissible: false),
            Center(
              child: Padding(
                padding: const EdgeInsets.all(Space.xl),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 420),
                  child: Material(
                    key: const Key('update.popup'),
                    color: context.colors.surface,
                    borderRadius: BorderRadius.circular(28),
                    elevation: 8,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(Space.xl, Space.xl, Space.xl, Space.l),
                      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        Icon(Icons.system_update_rounded, size: 48, color: context.colors.accent),
                        const SizedBox(height: Space.m),
                        Text('Update available', textAlign: TextAlign.center, style: tt.titleLarge),
                        const SizedBox(height: Space.s),
                        Text('Pingo ${u.latest.version} is ready with new features and fixes. Your chats stay as they are.',
                            textAlign: TextAlign.center, style: tt.bodyMedium?.copyWith(color: context.colors.textSecondary)),
                        const SizedBox(height: Space.l),
                        FilledButton(
                          key: const Key('update.view'),
                          onPressed: config.openUpdate,
                          child: const Text('Update now'),
                        ),
                        const SizedBox(height: Space.xs),
                        TextButton(key: const Key('update.later'), onPressed: config.dismiss, child: const Text('Later')),
                      ]),
                    ),
                  ),
                ),
              ),
            ),
          ]);
        },
      );
}

Future<void> showUpdateSheet(BuildContext context, AppConfigController config, UpdateInfo u) => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => SafeArea(child: Padding(padding: const EdgeInsets.all(Space.xl), child: _UpdateBody(config: config, info: u))),
    );

class _Required extends StatelessWidget {
  const _Required({required this.config, required this.info});

  final AppConfigController config;
  final UpdateInfo info;

  @override
  Widget build(BuildContext context) => Material(
        color: context.colors.canvas,
        child: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: Padding(padding: const EdgeInsets.all(Space.xl), child: _UpdateBody(config: config, info: info, required: true)),
            ),
          ),
        ),
      );
}

class _UpdateBody extends StatefulWidget {
  const _UpdateBody({required this.config, required this.info, this.required = false, this.onLater});

  final AppConfigController config;
  final UpdateInfo info;
  final bool required;
  final VoidCallback? onLater; // null = pop the sheet

  @override
  State<_UpdateBody> createState() => _UpdateBodyState();
}

class _UpdateBodyState extends State<_UpdateBody> {
  double? _progress;
  String? _error;

  Future<void> _install() async {
    setState(() => (_progress = 0, _error = null));
    final err = await installUpdate(widget.info.latest, (p) => mounted ? setState(() => _progress = p) : null);
    if (mounted) setState(() => (_progress = null, _error = err));
  }

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    final l = widget.info.latest;
    final android = widget.config.platform == 'android';
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Icon(Icons.system_update_rounded, size: 48, color: context.colors.accent),
      const SizedBox(height: Space.m),
      Text(widget.required ? 'Update required' : 'Update available', style: tt.headlineSmall, textAlign: TextAlign.center),
      Text(
        widget.required
            ? 'This version of Pingo is no longer supported. Update to keep chatting — your chats, media and settings stay.'
            : 'Pingo ${l.version} is ready. Your chats, media and settings stay.',
        textAlign: TextAlign.center,
      ),
      const SizedBox(height: Space.l),
      ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 260),
        child: SingleChildScrollView(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            for (final r in widget.info.history) ...[
              Text('Version ${r.version}', style: tt.titleSmall),
              if (r.notes.isNotEmpty) Text(r.notes, style: tt.bodyMedium),
              const SizedBox(height: Space.s),
            ],
          ]),
        ),
      ),
      const SizedBox(height: Space.l),
      if (_progress != null) ...[
        LinearProgressIndicator(value: _progress == 0 ? null : _progress),
        const SizedBox(height: Space.s),
        Text(android ? 'Downloading and verifying…' : 'Opening…', textAlign: TextAlign.center, style: tt.bodySmall),
      ],
      if (_error != null) Padding(padding: const EdgeInsets.only(bottom: Space.s), child: Text(_error!, textAlign: TextAlign.center, style: TextStyle(color: context.colors.danger))),
      FilledButton.icon(
        key: const Key('update.install'),
        onPressed: _progress != null ? null : _install,
        icon: const Icon(Icons.download_rounded),
        label: Text(android ? 'Download & install${l.size == null ? '' : ' (${(l.size! / 1048576).toStringAsFixed(1)} MB)'}' : 'Update'),
      ),
      if (!widget.required) TextButton(onPressed: widget.onLater ?? () => Navigator.maybePop(context), child: const Text('Later')),
    ]);
  }
}
