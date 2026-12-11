// Tells the user which chdman will be used (and lets them change it), warns
// when it is too old for ISO games, and lets them point to it by hand when
// it was not found.

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../core/chdman.dart';

/// Color of the "chdman is too old" warning. Material 3 has no warning color
/// of its own, so amber is used, like most apps do.
const Color _warningColor = Colors.amber;

/// Below this width (inside the card) the button moves under the texts, so
/// the texts keep enough room to wrap.
const double _minWidthForButtonBeside = 560;

class ChdmanBanner extends StatelessWidget {
  const ChdmanBanner({
    super.key,
    required this.chdmanPath,
    required this.info,
    required this.installHint,
    required this.onChdmanChosen,
    required this.onError,
    this.enabled = true,
  });

  /// Where chdman is, or null when it was not found.
  final String? chdmanPath;

  /// What chdman says about itself (its version), or null when it was not
  /// found.
  final ChdmanInfo? info;

  /// How to get chdman on this OS (from platform_utils.dart). Passed in so
  /// this widget does not depend on the platform code.
  final String installHint;

  /// Called with the path the user picked in the file dialog.
  final ValueChanged<String> onChdmanChosen;

  /// Called when the file dialog could not be opened.
  final ValueChanged<String> onError;

  /// False while converting: chdman cannot be changed in the middle of a run.
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    // Local copies, so Dart knows they cannot change after the null checks.
    final path = chdmanPath;
    final info = this.info;
    if (path == null) return _buildNotFound(context);

    final changeButton = TextButton(
      onPressed: enabled ? _locateChdman : null,
      child: const Text('Change…'),
    );
    if (info != null && !info.supportsCreateDvd) {
      return _buildTooOld(context, path, info, changeButton);
    }
    return _FoundLine(
      label: _usingLabel(path, info),
      path: path,
      button: changeButton,
    );
  }

  /// The red card shown when chdman was not found.
  Widget _buildNotFound(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final color = scheme.onErrorContainer;
    return _BannerCard(
      color: scheme.errorContainer,
      icon: Icon(Icons.warning_amber_rounded, color: color),
      texts: [
        Text(
          'chdman not found',
          style: theme.textTheme.titleMedium?.copyWith(color: color),
        ),
        Text(
          installHint,
          style: theme.textTheme.bodyMedium?.copyWith(color: color),
        ),
      ],
      button: FilledButton.tonal(
        onPressed: enabled ? _locateChdman : null,
        child: const Text('Locate chdman…'),
      ),
    );
  }

  /// The warning shown when chdman is older than MAME 0.255: it has no
  /// `createdvd`, so ISO games cannot be converted (CUE/BIN still can).
  Widget _buildTooOld(
    BuildContext context,
    String path,
    ChdmanInfo info,
    Widget button,
  ) {
    final theme = Theme.of(context);
    const minimumVersion = '0.${ChdmanInfo.minimumMinorForCreateDvd}';
    return _BannerCard(
      // Same rounded corners as every Material 3 card, with an amber outline.
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(12)),
        side: BorderSide(color: _warningColor),
      ),
      icon: const Icon(Icons.warning_amber_rounded, color: _warningColor),
      texts: [
        _ChdmanLabel(
          label: _usingLabel(path, info),
          path: path,
          style: theme.textTheme.bodyMedium,
        ),
        Text(
          "This chdman (${info.version}) can't convert ISO/DVD images: "
          'createdvd needs MAME $minimumVersion or newer. '
          'CUE/BIN games still work.',
          style: theme.textTheme.bodyMedium?.copyWith(color: _warningColor),
        ),
        Text(
          installHint,
          style: theme.textTheme.bodySmall
              ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
        ),
      ],
      button: button,
    );
  }

  /// "Using chdman 0.264 · /usr/bin/chdman" (without the version when it
  /// could not be read).
  static String _usingLabel(String path, ChdmanInfo? info) {
    final version = info?.version;
    final name = version == null ? 'chdman' : 'chdman $version';
    return 'Using $name · $path';
  }

  Future<void> _locateChdman() async {
    try {
      // pickFile() is the single-file picker of file_picker 13; it returns
      // null when the user cancels.
      final file = await FilePicker.pickFile(dialogTitle: 'Locate chdman');
      final path = file?.path;
      if (path != null) onChdmanChosen(path);
    } catch (error) {
      onError('Could not open the file dialog: $error');
    }
  }
}

/// A discreet line showing which chdman will be used, with a button to
/// change it.
class _FoundLine extends StatelessWidget {
  const _FoundLine({
    required this.label,
    required this.path,
    required this.button,
  });

  final String label;
  final String path;
  final Widget button;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = theme.colorScheme.onSurfaceVariant;
    return Row(
      children: [
        Icon(Icons.check_circle_outline, size: 16, color: color),
        const SizedBox(width: 8),
        Expanded(
          child: _ChdmanLabel(
            label: label,
            path: path,
            style: theme.textTheme.bodySmall?.copyWith(color: color),
          ),
        ),
        const SizedBox(width: 8),
        button,
      ],
    );
  }
}

/// The "Using chdman …" text on one line, shortened with "…" when it does
/// not fit. Hovering it shows the full path.
class _ChdmanLabel extends StatelessWidget {
  const _ChdmanLabel({required this.label, required this.path, this.style});

  final String label;
  final String path;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: path,
      child: Text(
        label,
        style: style,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
    );
  }
}

/// A card with an icon, some texts and a button.
///
/// On wide windows the button sits to the right of the texts; on narrow ones
/// it moves below them, so the texts always keep enough room to wrap.
class _BannerCard extends StatelessWidget {
  const _BannerCard({
    required this.icon,
    required this.texts,
    required this.button,
    this.color,
    this.shape,
  });

  final Widget icon;
  final List<Widget> texts;
  final Widget button;

  /// Background of the card; null for the theme's default.
  final Color? color;

  /// Outline of the card; null for the theme's default.
  final ShapeBorder? shape;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: EdgeInsets.zero,
      color: color,
      shape: shape,
      child: Padding(
        padding: const EdgeInsets.all(16),
        // LayoutBuilder tells how wide the inside of the card is.
        child: LayoutBuilder(
          builder: (context, constraints) {
            final narrow = constraints.maxWidth < _minWidthForButtonBeside;
            return Row(
              crossAxisAlignment: narrow
                  ? CrossAxisAlignment.start
                  : CrossAxisAlignment.center,
              children: [
                icon,
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    spacing: 4,
                    children: [
                      ...texts,
                      if (narrow) ...[const SizedBox(height: 8), button],
                    ],
                  ),
                ),
                if (!narrow) ...[const SizedBox(width: 16), button],
              ],
            );
          },
        ),
      ),
    );
  }
}
