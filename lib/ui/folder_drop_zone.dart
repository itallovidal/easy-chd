// The place where the user drops (or picks) the folder with their games.
//
// Before a folder is chosen it is a big card that fills the window; after
// that it shrinks to one line with the folder path and a "Change folder"
// button. Both forms accept drops.

import 'package:desktop_drop/desktop_drop.dart';
import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

class FolderDropZone extends StatefulWidget {
  const FolderDropZone({
    super.key,
    required this.folder,
    required this.onFolderChosen,
    required this.onError,
    this.enabled = true,
  });

  /// The chosen folder, or null to show the big "drop here" card.
  final String? folder;

  /// Called with the dropped or picked path. It may still be a file: the
  /// controller checks that and tells the user.
  final ValueChanged<String> onFolderChosen;

  /// Called with a message when the drop or the folder dialog failed.
  final ValueChanged<String> onError;

  /// False while converting, or while a confirmation dialog covers the page:
  /// drops and clicks are ignored. (desktop_drop still delivers drops under
  /// a dialog, so the page must switch the zone off itself.)
  final bool enabled;

  @override
  State<FolderDropZone> createState() => _FolderDropZoneState();
}

class _FolderDropZoneState extends State<FolderDropZone> {
  /// True while something is being dragged over the zone.
  bool _dragging = false;

  @override
  Widget build(BuildContext context) {
    final folder = widget.folder;
    return DropTarget(
      // The target always listens; while disabled, drags are simply ignored.
      // (Switching DropTarget.enable off while something hovers would call
      // onDragExited in the middle of a rebuild.)
      onDragEntered: (_) {
        if (widget.enabled) setState(() => _dragging = true);
      },
      onDragExited: (_) => setState(() => _dragging = false),
      onDragDone: _handleDrop,
      child: folder == null
          ? _buildLarge(context)
          : _buildCompact(context, folder),
    );
  }

  /// The big card shown before any folder was chosen.
  Widget _buildLarge(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Material(
      color: _dragging
          ? scheme.primary.withValues(alpha: 0.12)
          : Colors.transparent,
      shape: _border(scheme, radius: 16),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: widget.enabled ? _pickFolder : null,
        child: Center(
          // Scrolls only if the window is too small for the text: never
          // overflows.
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.folder_open_outlined,
                  size: 64,
                  color: _dragging ? scheme.primary : scheme.onSurfaceVariant,
                ),
                const SizedBox(height: 16),
                Text(
                  'Drop a folder here or click to choose',
                  style: theme.textTheme.titleMedium,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 8),
                Text(
                  'Every .iso and .cue inside it, including subfolders, '
                  'will be listed.',
                  style: theme.textTheme.bodySmall
                      ?.copyWith(color: scheme.onSurfaceVariant),
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// One line with the folder path, shown once a folder was chosen.
  Widget _buildCompact(BuildContext context, String folder) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Material(
      color: _dragging
          ? scheme.primary.withValues(alpha: 0.12)
          : Colors.transparent,
      shape: _border(scheme, radius: 12),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Row(
          children: [
            Icon(Icons.folder_outlined, color: scheme.onSurfaceVariant),
            const SizedBox(width: 12),
            Expanded(
              child: Tooltip(
                message: folder,
                child: Text(
                  folder,
                  style: theme.textTheme.bodyLarge,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
            const SizedBox(width: 12),
            OutlinedButton(
              onPressed: widget.enabled ? _pickFolder : null,
              child: const Text('Change folder'),
            ),
          ],
        ),
      ),
    );
  }

  /// Outline of the zone; thicker and in the accent color while dragging.
  ShapeBorder _border(ColorScheme scheme, {required double radius}) {
    return RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(radius),
      side: BorderSide(
        color: _dragging ? scheme.primary : scheme.outlineVariant,
        width: _dragging ? 2 : 1,
      ),
    );
  }

  void _handleDrop(DropDoneDetails details) {
    if (!mounted) return;
    setState(() => _dragging = false);
    if (!widget.enabled) return;

    // Easy CHD converts one folder at a time, so only the first dropped item
    // is used. Files are accepted too: the controller then answers "drop a
    // folder, not a file" instead of refusing silently.
    final path = details.files.firstOrNull?.path ?? '';
    if (path.isEmpty) {
      widget.onError('Please drop a folder from your file manager.');
    } else {
      widget.onFolderChosen(path);
    }
  }

  Future<void> _pickFolder() async {
    try {
      // pickDirectory() returns a file:// URI on desktop, or null when the
      // user cancels. (getDirectoryPath() is deprecated since 13.4.0.)
      final uri = await FilePicker.pickDirectory(
        dialogTitle: 'Choose the folder with your games',
      );
      if (uri == null || !mounted) return;
      widget.onFolderChosen(uri.toFilePath());
    } catch (error) {
      widget.onError('Could not open the folder dialog: $error');
    }
  }
}
