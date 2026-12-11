// The place where the user drops (or picks) the folder with their games, or
// a single game (.iso / .cue).
//
// Before anything is chosen it is a big card that fills the window; after
// that it shrinks to one line with the path and the "Choose folder…" and
// "Choose game…" buttons. Both forms accept drops.

import 'package:desktop_drop/desktop_drop.dart';
import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

class FolderDropZone extends StatefulWidget {
  const FolderDropZone({
    super.key,
    required this.folder,
    this.singleGamePath,
    required this.onPathChosen,
    required this.onError,
    this.enabled = true,
  });

  /// The chosen folder, or null to show the big "drop here" card. For a
  /// single game, the folder that contains it.
  final String? folder;

  /// The chosen game file when a single game was opened, or null when a
  /// whole folder was.
  final String? singleGamePath;

  /// Called with the dropped or picked path: a folder or a game file. A
  /// dropped path may be anything (another kind of file, for example): the
  /// controller checks it and tells the user.
  final ValueChanged<String> onPathChosen;

  /// Called with a message when the drop or a file dialog failed.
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
                  'Drop a folder or a game here',
                  style: theme.textTheme.titleMedium,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 8),
                Text(
                  'A folder: every .iso and .cue inside it, including '
                  'subfolders, will be listed.\n'
                  'A game: only that .iso or .cue will be converted.',
                  style: theme.textTheme.bodySmall
                      ?.copyWith(color: scheme.onSurfaceVariant),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 16),
                _buildChooseButtons(),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// One line with the path, shown once a folder or a game was chosen.
  Widget _buildCompact(BuildContext context, String folder) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final game = widget.singleGamePath;
    final path = game ?? folder;
    final pathLine = Row(
      children: [
        Icon(
          game == null ? Icons.folder_outlined : Icons.album_outlined,
          color: scheme.onSurfaceVariant,
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Tooltip(
            message: path,
            child: Text(
              path,
              style: theme.textTheme.bodyLarge,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ),
      ],
    );
    return Material(
      color: _dragging
          ? scheme.primary.withValues(alpha: 0.12)
          : Colors.transparent,
      shape: _border(scheme, radius: 12),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        // On narrow windows the buttons go under the path, so the path
        // keeps enough room to be read.
        child: LayoutBuilder(
          builder: (context, constraints) => constraints.maxWidth >= 560
              ? Row(
                  children: [
                    Expanded(child: pathLine),
                    const SizedBox(width: 12),
                    _buildChooseButtons(),
                  ],
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    pathLine,
                    const SizedBox(height: 8),
                    _buildChooseButtons(),
                  ],
                ),
        ),
      ),
    );
  }

  /// "Choose folder…" and "Choose game…". A Wrap, so they go on two lines
  /// instead of overflowing a very narrow window.
  Widget _buildChooseButtons() {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      alignment: WrapAlignment.center,
      children: [
        OutlinedButton.icon(
          onPressed: widget.enabled ? _pickFolder : null,
          icon: const Icon(Icons.folder_open_outlined),
          label: const Text('Choose folder…'),
        ),
        OutlinedButton.icon(
          onPressed: widget.enabled ? _pickGame : null,
          icon: const Icon(Icons.album_outlined),
          label: const Text('Choose game…'),
        ),
      ],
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

    // Easy CHD opens one folder (or one game) at a time, so only the first
    // dropped item is used. Any file is passed on: the controller says what
    // is wrong with it instead of refusing silently.
    final path = details.files.firstOrNull?.path ?? '';
    if (path.isEmpty) {
      widget.onError('Please drop a folder or a game from your file manager.');
    } else {
      widget.onPathChosen(path);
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
      widget.onPathChosen(uri.toFilePath());
    } catch (error) {
      widget.onError('Could not open the folder dialog: $error');
    }
  }

  Future<void> _pickGame() async {
    try {
      // An empty list when the user cancels.
      final files = await FilePicker.pickFiles(
        dialogTitle: 'Choose a game (.iso or .cue)',
        type: FileType.custom,
        allowedExtensions: const ['iso', 'cue'],
      );
      final path = files.firstOrNull?.path;
      if (path == null || !mounted) return;
      widget.onPathChosen(path);
    } catch (error) {
      widget.onError('Could not open the file dialog: $error');
    }
  }
}
