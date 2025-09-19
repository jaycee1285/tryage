import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'dart:io';
import 'dart:convert';
import 'package:file_picker/file_picker.dart';
import 'package:path/path.dart' as path;
import 'package:permission_handler/permission_handler.dart';
import 'package:path_provider/path_provider.dart';

void main() {
  runApp(const FileSorterApp());
}

class FileSorterApp extends StatelessWidget {
  const FileSorterApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'File Sorter',
      theme: ThemeData(
        // Use Material 3 with system colors
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor:
              Colors.blue, // Fallback, will use system accent if available
          brightness: Brightness.light,
        ),
      ),
      darkTheme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: Colors.blue,
          brightness: Brightness.dark,
        ),
      ),
      themeMode: ThemeMode.system, // Follow system theme
      home: const FileSorterHome(),
    );
  }
}

class FileSorterHome extends StatefulWidget {
  const FileSorterHome({super.key});

  @override
  State<FileSorterHome> createState() => _FileSorterHomeState();
}

class _FileSorterHomeState extends State<FileSorterHome> {
  String? _sourceDirectory;
  List<FileSystemEntity> _files = [];
  List<String> _targetDirectories = [];
  Set<int> _selectedFileIndices = {};
  int? _lastSelectedIndex;
  bool _isLongPressMode = false; // For Android multi-select
  int _focusedIndex = 0; // For keyboard navigation
  bool _useDetailView = true; // Toggle between grid and detail view
  final FocusNode _listFocusNode = FocusNode();
  final ScrollController _scrollController = ScrollController();

  @override
  void initState() {
    super.initState();
    // Don't register global keyboard handler - we'll use Focus widget instead
    if (Platform.isAndroid) {
      _requestPermissions();
      _loadDefaultDirectories();
    }
  }

  Future<void> _requestPermissions() async {
    if (Platform.isAndroid) {
      // Request storage permissions for Android
      if (await Permission.storage.isDenied) {
        await Permission.storage.request();
      }
      // For Android 11+ (API 30+)
      if (await Permission.manageExternalStorage.isDenied) {
        await Permission.manageExternalStorage.request();
      }
    }
  }

  Future<void> _loadDefaultDirectories() async {
    if (Platform.isAndroid) {
      // Load common Android directories
      try {
        // Get app-specific directories first
        final extDir = await getExternalStorageDirectory();
        final dlDir = await getDownloadsDirectory();

        // Add them if they exist
        if (extDir != null && !_targetDirectories.contains(extDir.path)) {
          setState(() {
            _targetDirectories.add(extDir.path);
          });
        }

        if (dlDir != null && !_targetDirectories.contains(dlDir.path)) {
          setState(() {
            _targetDirectories.add(dlDir.path);
          });
        }

        // Add common Android directories if they exist
        final commonPaths = [
          '/storage/emulated/0/Download',
          '/storage/emulated/0/Documents',
          '/storage/emulated/0/Pictures',
          '/storage/emulated/0/DCIM',
        ];

        for (String path in commonPaths) {
          if (await Directory(path).exists()) {
            setState(() {
              if (!_targetDirectories.contains(path)) {
                _targetDirectories.add(path);
              }
            });
          }
        }
      } catch (e) {
        print('Error loading default directories: $e');
      }
    }
  }

  @override
  void dispose() {
    _listFocusNode.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _scrollToFocused() {
    if (!_scrollController.hasClients) return;

    if (_useDetailView) {
      // For list view, each item is 36 pixels
      final itemHeight = 36.0;
      final viewportHeight = _scrollController.position.viewportDimension;
      final currentScroll = _scrollController.offset;
      final itemTop = _focusedIndex * itemHeight;
      final itemBottom = itemTop + itemHeight;

      if (itemTop < currentScroll) {
        _scrollController.animateTo(
          itemTop,
          duration: const Duration(milliseconds: 100),
          curve: Curves.easeOut,
        );
      } else if (itemBottom > currentScroll + viewportHeight) {
        _scrollController.animateTo(
          itemBottom - viewportHeight,
          duration: const Duration(milliseconds: 100),
          curve: Curves.easeOut,
        );
      }
    } else {
      // For grid view, calculate based on row
      final width = MediaQuery.of(context).size.width;
      final columns = width < 600
          ? 2
          : width < 900
              ? 3
              : width < 1200
                  ? 4
                  : 5;
      final row = _focusedIndex ~/ columns;
      final itemHeight = (width < 600 ? 2.0 : 2.2) *
              ((width - 32 - (columns - 1) * 8) / columns) /
              2.2 +
          8;
      final viewportHeight = _scrollController.position.viewportDimension;
      final currentScroll = _scrollController.offset;
      final itemTop = row * itemHeight;
      final itemBottom = itemTop + itemHeight;

      if (itemTop < currentScroll) {
        _scrollController.animateTo(
          itemTop,
          duration: const Duration(milliseconds: 100),
          curve: Curves.easeOut,
        );
      } else if (itemBottom > currentScroll + viewportHeight) {
        _scrollController.animateTo(
          itemBottom - viewportHeight,
          duration: const Duration(milliseconds: 100),
          curve: Curves.easeOut,
        );
      }
    }
  }

  KeyEventResult _handleListKeyEvent(FocusNode node, KeyEvent event) {
    if (event is KeyDownEvent) {
      final isShift = HardwareKeyboard.instance.isShiftPressed;
      final isCtrl = HardwareKeyboard.instance.isControlPressed;

      // Always handle arrow keys to prevent focus traversal
      if (event.logicalKey == LogicalKeyboardKey.arrowDown ||
          event.logicalKey == LogicalKeyboardKey.arrowUp ||
          event.logicalKey == LogicalKeyboardKey.arrowLeft ||
          event.logicalKey == LogicalKeyboardKey.arrowRight) {
        if (_files.isEmpty) {
          return KeyEventResult
              .handled; // Prevent focus change even with no files
        }

        if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
          setState(() {
            final oldFocus = _focusedIndex;

            if (_useDetailView) {
              _focusedIndex = (_focusedIndex + 1).clamp(0, _files.length - 1);
            } else {
              final width = MediaQuery.of(context).size.width;
              final columns = width < 600
                  ? 2
                  : width < 900
                      ? 3
                      : width < 1200
                          ? 4
                          : 5;
              _focusedIndex =
                  (_focusedIndex + columns).clamp(0, _files.length - 1);
            }

            if (isShift) {
              // Initialize anchor on first shift press
              if (_lastSelectedIndex == null) {
                _lastSelectedIndex = oldFocus;
                _selectedFileIndices.add(oldFocus);
              }

              // Clear and rebuild selection from anchor to current
              _selectedFileIndices.clear();
              int start = _lastSelectedIndex! < _focusedIndex
                  ? _lastSelectedIndex!
                  : _focusedIndex;
              int end = _lastSelectedIndex! > _focusedIndex
                  ? _lastSelectedIndex!
                  : _focusedIndex;
              for (int i = start; i <= end; i++) {
                _selectedFileIndices.add(i);
              }
            } else {
              // Reset anchor when shift is released
              _lastSelectedIndex = _focusedIndex;
              if (!isCtrl) {
                _selectedFileIndices = {_focusedIndex};
              }
            }
          });
          _scrollToFocused();
          return KeyEventResult.handled;
        }

        if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
          setState(() {
            final oldFocus = _focusedIndex;

            if (_useDetailView) {
              _focusedIndex = (_focusedIndex - 1).clamp(0, _files.length - 1);
            } else {
              final width = MediaQuery.of(context).size.width;
              final columns = width < 600
                  ? 2
                  : width < 900
                      ? 3
                      : width < 1200
                          ? 4
                          : 5;
              _focusedIndex =
                  (_focusedIndex - columns).clamp(0, _files.length - 1);
            }

            if (isShift) {
              if (_lastSelectedIndex == null) {
                _lastSelectedIndex = oldFocus;
                _selectedFileIndices.add(oldFocus);
              }

              _selectedFileIndices.clear();
              int start = _lastSelectedIndex! < _focusedIndex
                  ? _lastSelectedIndex!
                  : _focusedIndex;
              int end = _lastSelectedIndex! > _focusedIndex
                  ? _lastSelectedIndex!
                  : _focusedIndex;
              for (int i = start; i <= end; i++) {
                _selectedFileIndices.add(i);
              }
            } else {
              _lastSelectedIndex = _focusedIndex;
              if (!isCtrl) {
                _selectedFileIndices = {_focusedIndex};
              }
            }
          });
          _scrollToFocused();
          return KeyEventResult.handled;
        }

        if (event.logicalKey == LogicalKeyboardKey.arrowLeft) {
          setState(() {
            final oldFocus = _focusedIndex;
            _focusedIndex = (_focusedIndex - 1).clamp(0, _files.length - 1);

            if (isShift) {
              if (_lastSelectedIndex == null) {
                _lastSelectedIndex = oldFocus;
                _selectedFileIndices.add(oldFocus);
              }

              _selectedFileIndices.clear();
              int start = _lastSelectedIndex! < _focusedIndex
                  ? _lastSelectedIndex!
                  : _focusedIndex;
              int end = _lastSelectedIndex! > _focusedIndex
                  ? _lastSelectedIndex!
                  : _focusedIndex;
              for (int i = start; i <= end; i++) {
                _selectedFileIndices.add(i);
              }
            } else {
              _lastSelectedIndex = _focusedIndex;
              if (!isCtrl) {
                _selectedFileIndices = {_focusedIndex};
              }
            }
          });
          _scrollToFocused();
          return KeyEventResult.handled;
        }

        if (event.logicalKey == LogicalKeyboardKey.arrowRight) {
          setState(() {
            final oldFocus = _focusedIndex;
            _focusedIndex = (_focusedIndex + 1).clamp(0, _files.length - 1);

            if (isShift) {
              if (_lastSelectedIndex == null) {
                _lastSelectedIndex = oldFocus;
                _selectedFileIndices.add(oldFocus);
              }

              _selectedFileIndices.clear();
              int start = _lastSelectedIndex! < _focusedIndex
                  ? _lastSelectedIndex!
                  : _focusedIndex;
              int end = _lastSelectedIndex! > _focusedIndex
                  ? _lastSelectedIndex!
                  : _focusedIndex;
              for (int i = start; i <= end; i++) {
                _selectedFileIndices.add(i);
              }
            } else {
              _lastSelectedIndex = _focusedIndex;
              if (!isCtrl) {
                _selectedFileIndices = {_focusedIndex};
              }
            }
          });
          _scrollToFocused();
          return KeyEventResult.handled;
        }
      }

      // Tab key - allow normal focus traversal
      if (event.logicalKey == LogicalKeyboardKey.tab) {
        return KeyEventResult.ignored;
      }

      // Other keyboard shortcuts
      if (event.logicalKey == LogicalKeyboardKey.keyA && isCtrl) {
        setState(() {
          _selectedFileIndices =
              Set.from(List.generate(_files.length, (i) => i));
        });
        return KeyEventResult.handled;
      }

      if (event.logicalKey == LogicalKeyboardKey.escape) {
        setState(() {
          _selectedFileIndices.clear();
          _isLongPressMode = false;
          _lastSelectedIndex = null;
        });
        return KeyEventResult.handled;
      }

      if (event.logicalKey == LogicalKeyboardKey.keyD && isCtrl) {
        setState(() {
          _useDetailView = !_useDetailView;
        });
        return KeyEventResult.handled;
      }

      if (event.logicalKey == LogicalKeyboardKey.space && _files.isNotEmpty) {
        setState(() {
          if (_selectedFileIndices.contains(_focusedIndex)) {
            _selectedFileIndices.remove(_focusedIndex);
          } else {
            _selectedFileIndices.add(_focusedIndex);
          }
          _lastSelectedIndex = _focusedIndex;
        });
        return KeyEventResult.handled;
      }

      if (event.logicalKey == LogicalKeyboardKey.enter) {
        if (_selectedFileIndices.isNotEmpty && _targetDirectories.isNotEmpty) {
          _moveFilesToTarget(_targetDirectories[0]);
        }
        return KeyEventResult.handled;
      }
    }

    return KeyEventResult.ignored;
  }

  bool _handleKeyEvent(KeyEvent event) {
    if (event is KeyDownEvent) {
      if (event.logicalKey == LogicalKeyboardKey.keyA &&
          HardwareKeyboard.instance.isControlPressed) {
        setState(() {
          _selectedFileIndices =
              Set.from(List.generate(_files.length, (i) => i));
        });
        return true;
      } else if (event.logicalKey == LogicalKeyboardKey.escape) {
        setState(() {
          _selectedFileIndices.clear();
          _isLongPressMode = false;
        });
        return true;
      }
    }
    return false;
  }

  // Custom directory picker for Linux - tries kdialog first, then zenity, then file_picker
  Future<String?> _pickDirectoryLinux() async {
    try {
      // Check if we're on Linux
      if (!Platform.isLinux) {
        return await FilePicker.platform.getDirectoryPath();
      }

      // First try kdialog (better control, detailed view)
      try {
        final kdialogCheck = await Process.run('which', ['kdialog']);
        if (kdialogCheck.exitCode == 0) {
          final result = await Process.run(
            'kdialog',
            [
              '--getexistingdirectory',
              _sourceDirectory ?? Directory.current.path,
              '--title', 'Select Directory',
              // KDialog specific options for better UX
              '--geometry', '900x600', // Set window size
            ],
            stdoutEncoding: utf8,
            stderrEncoding: utf8,
          );

          if (result.exitCode == 0 &&
              result.stdout.toString().trim().isNotEmpty) {
            return result.stdout.toString().trim();
          }
        }
      } catch (e) {
        print('kdialog not available, trying zenity...');
      }

      // Fallback to zenity if kdialog isn't available
      try {
        final zenityCheck = await Process.run('which', ['zenity']);
        if (zenityCheck.exitCode == 0) {
          final result = await Process.run(
            'zenity',
            [
              '--file-selection',
              '--directory',
              '--title=Select Directory',
              '--width=800',
              '--height=600',
            ],
            stdoutEncoding: utf8,
            stderrEncoding: utf8,
          );

          if (result.exitCode == 0 &&
              result.stdout.toString().trim().isNotEmpty) {
            return result.stdout.toString().trim();
          }
        }
      } catch (e) {
        print('zenity not available either, trying file_picker...');
      }

      // Final fallback to file_picker
      return await FilePicker.platform.getDirectoryPath();
    } catch (e) {
      print('Error picking directory: $e');
      return null;
    }
  }

  Future<void> _selectSourceDirectory() async {
    if (Platform.isAndroid) {
      // For Android, show a dialog with common directories
      final result = await showDialog<String>(
        context: context,
        builder: (context) => _AndroidDirectoryPicker(),
      );
      if (result != null) {
        setState(() {
          _sourceDirectory = result;
          _loadFiles();
          _selectedFileIndices.clear();
        });
      }
    } else {
      // Use custom picker for Linux (kdialog/zenity), regular picker for other desktop platforms
      String? selectedDirectory;

      if (Platform.isLinux) {
        selectedDirectory = await _pickDirectoryLinux();
      } else {
        try {
          selectedDirectory = await FilePicker.platform.getDirectoryPath();
        } catch (e) {
          print('Error picking directory: $e');
        }
      }

      if (selectedDirectory != null) {
        setState(() {
          _sourceDirectory = selectedDirectory;
          _loadFiles();
          _selectedFileIndices.clear();
        });
      } else if (Platform.isLinux) {
        // Fallback to text input if both kdialog and zenity fail on Linux
        final result = await showDialog<String>(
          context: context,
          builder: (context) => _PathInputDialog(
            title: 'Enter Source Directory Path',
            initialPath: _sourceDirectory ?? Directory.current.path,
          ),
        );
        if (result != null && await Directory(result).exists()) {
          setState(() {
            _sourceDirectory = result;
            _loadFiles();
            _selectedFileIndices.clear();
          });
        }
      }
    }
  }

  void _loadFiles() {
    if (_sourceDirectory != null) {
      final dir = Directory(_sourceDirectory!);
      setState(() {
        _files = dir.listSync().where((entity) => entity is File).toList()
          ..sort(
              (a, b) => path.basename(a.path).compareTo(path.basename(b.path)));

        // Reset focus to first file and request focus for the list
        _focusedIndex = 0;
        if (_files.isNotEmpty) {
          // Request focus after the widget rebuilds
          WidgetsBinding.instance.addPostFrameCallback((_) {
            _listFocusNode.requestFocus();
          });
        }
      });
    }
  }

  Future<void> _addTargetDirectory() async {
    if (Platform.isAndroid) {
      final result = await showDialog<String>(
        context: context,
        builder: (context) => _AndroidDirectoryPicker(),
      );
      if (result != null && !_targetDirectories.contains(result)) {
        setState(() {
          _targetDirectories.add(result);
        });
      }
    } else {
      // Use custom picker for Linux (kdialog/zenity), regular picker for other desktop platforms
      String? selectedDirectory;

      if (Platform.isLinux) {
        selectedDirectory = await _pickDirectoryLinux();
      } else {
        try {
          selectedDirectory = await FilePicker.platform.getDirectoryPath();
        } catch (e) {
          print('Error picking directory: $e');
        }
      }

      if (selectedDirectory != null) {
        final dir = selectedDirectory; // Create a non-nullable local variable
        if (!_targetDirectories.contains(dir)) {
          setState(() {
            _targetDirectories.add(dir);
          });
        }
      } else if (Platform.isLinux) {
        // Fallback to text input if both kdialog and zenity fail on Linux
        final result = await showDialog<String>(
          context: context,
          builder: (context) => _PathInputDialog(
            title: 'Enter Target Directory Path',
            initialPath: _sourceDirectory ?? Directory.current.path,
          ),
        );
        if (result != null &&
            await Directory(result).exists() &&
            !_targetDirectories.contains(result)) {
          setState(() {
            _targetDirectories.add(result);
          });
        }
      }
    }
  }

  void _removeTargetDirectory(int index) {
    setState(() {
      _targetDirectories.removeAt(index);
    });
  }

  void _toggleFileSelection(int index, {bool isLongPress = false}) {
    setState(() {
      if (Platform.isAndroid || Platform.isIOS) {
        // Touch-based selection
        if (isLongPress) {
          _isLongPressMode = true;
          _selectedFileIndices = {index};
        } else if (_isLongPressMode) {
          if (_selectedFileIndices.contains(index)) {
            _selectedFileIndices.remove(index);
          } else {
            _selectedFileIndices.add(index);
          }
        } else {
          // Single tap in normal mode - just select this one
          _selectedFileIndices = {index};
        }
      } else {
        // Desktop selection logic
        if (HardwareKeyboard.instance.isShiftPressed &&
            _lastSelectedIndex != null) {
          int start = _lastSelectedIndex! < index ? _lastSelectedIndex! : index;
          int end = _lastSelectedIndex! > index ? _lastSelectedIndex! : index;
          for (int i = start; i <= end; i++) {
            _selectedFileIndices.add(i);
          }
        } else if (HardwareKeyboard.instance.isControlPressed) {
          if (_selectedFileIndices.contains(index)) {
            _selectedFileIndices.remove(index);
          } else {
            _selectedFileIndices.add(index);
          }
        } else {
          _selectedFileIndices = {index};
        }
      }
      _lastSelectedIndex = index;
    });
  }

  Future<void> _moveFilesToTarget(String targetDir) async {
    if (_selectedFileIndices.isEmpty) return;

    List<FileSystemEntity> filesToMove = [];
    for (int index in _selectedFileIndices) {
      filesToMove.add(_files[index]);
    }

    int movedCount = 0;
    for (var file in filesToMove) {
      String fileName = path.basename(file.path);
      String newPath = path.join(targetDir, fileName);
      try {
        await File(file.path).rename(newPath);
        movedCount++;
      } catch (e) {
        print('Error moving file: $e');
        // On Android, might need to copy and delete instead
        try {
          await File(file.path).copy(newPath);
          await File(file.path).delete();
          movedCount++;
        } catch (e2) {
          print('Error copying file: $e2');
        }
      }
    }

    // Show feedback
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Moved $movedCount file(s)')),
      );
    }

    // Reload files and clear selection
    _loadFiles();
    setState(() {
      _selectedFileIndices.clear();
      _isLongPressMode = false;
    });
  }

  int _getGridColumns() {
    final width = MediaQuery.of(context).size.width;
    if (width < 600) return 2;
    if (width < 900) return 3;
    if (width < 1200) return 4;
    return 5;
  }

  String _formatFileSize(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    if (bytes < 1024 * 1024 * 1024)
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(1)} GB';
  }

  String _formatDate(DateTime date) {
    final now = DateTime.now();
    final diff = now.difference(date);

    if (diff.inDays == 0) {
      return 'Today ${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}';
    } else if (diff.inDays == 1) {
      return 'Yesterday';
    } else if (diff.inDays < 7) {
      return '${diff.inDays} days ago';
    } else {
      return '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
    }
  }

  Widget _buildDetailView() {
    final colorScheme = Theme.of(context).colorScheme;
    return ListView.builder(
      controller: _scrollController,
      padding: const EdgeInsets.all(8),
      itemCount: _files.length,
      itemExtent: 36, // Fixed height for better performance and more density
      // Disable keyboard scrolling - we handle it manually
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.manual,
      itemBuilder: (context, index) {
        final file = _files[index];
        final fileName = path.basename(file.path);
        final isSelected = _selectedFileIndices.contains(index);
        final isFocused = _focusedIndex == index;
        final fileStat = file.statSync();

        Widget listTile = Container(
          decoration: BoxDecoration(
            color: isSelected
                ? colorScheme.primaryContainer
                : isFocused
                    ? colorScheme.surfaceVariant.withOpacity(0.3)
                    : colorScheme.surface,
            border: Border.all(
              color: isSelected
                  ? colorScheme.primary
                  : isFocused
                      ? colorScheme.outline
                      : Colors.transparent,
              width: isSelected ? 2 : 1,
            ),
            borderRadius: BorderRadius.circular(4),
          ),
          child: InkWell(
            onTap: () => _toggleFileSelection(index),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              child: Row(
                children: [
                  Icon(
                    Icons.insert_drive_file,
                    size: 20,
                    color: colorScheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    flex: 3,
                    child: Text(
                      fileName,
                      style: TextStyle(
                        fontSize: 13,
                        color: isSelected
                            ? colorScheme.onPrimaryContainer
                            : colorScheme.onSurface,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: 12),
                  SizedBox(
                    width: 80,
                    child: Text(
                      _formatFileSize(fileStat.size),
                      style: TextStyle(
                        fontSize: 12,
                        color: isSelected
                            ? colorScheme.onPrimaryContainer
                            : colorScheme.onSurfaceVariant,
                      ),
                      textAlign: TextAlign.right,
                    ),
                  ),
                  const SizedBox(width: 12),
                  SizedBox(
                    width: 120,
                    child: Text(
                      _formatDate(fileStat.modified),
                      style: TextStyle(
                        fontSize: 12,
                        color: isSelected
                            ? colorScheme.onPrimaryContainer
                            : colorScheme.onSurfaceVariant,
                      ),
                      textAlign: TextAlign.right,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );

        return Draggable<Set<int>>(
          data: isSelected ? _selectedFileIndices : {index},
          feedback: Material(
            elevation: 4,
            child: Container(
              padding: const EdgeInsets.all(8),
              color: colorScheme.primaryContainer,
              child: Text(
                isSelected ? '${_selectedFileIndices.length} files' : fileName,
                style: TextStyle(
                    fontSize: 12, color: colorScheme.onPrimaryContainer),
              ),
            ),
          ),
          child: listTile,
        );
      },
    );
  }

  Widget _buildGridView(int gridColumns, bool isPhone) {
    final colorScheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.all(16),
      child: GridView.builder(
        controller: _scrollController,
        // Disable keyboard scrolling - we handle it manually
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.manual,
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: gridColumns,
          childAspectRatio: isPhone ? 2.0 : 2.2,
          crossAxisSpacing: 8,
          mainAxisSpacing: 8,
        ),
        itemCount: _files.length,
        itemBuilder: (context, index) {
          final file = _files[index];
          final fileName = path.basename(file.path);
          final isSelected = _selectedFileIndices.contains(index);
          final isFocused = _focusedIndex == index;
          final fileStat = file.statSync();

          Widget fileCard = GestureDetector(
            onTap: () => _toggleFileSelection(index),
            onLongPress: Platform.isAndroid || Platform.isIOS
                ? () => _toggleFileSelection(index, isLongPress: true)
                : null,
            child: Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: isSelected
                    ? colorScheme.primaryContainer
                    : isFocused
                        ? colorScheme.surfaceVariant.withOpacity(0.3)
                        : colorScheme.surface,
                border: Border.all(
                  color: isSelected
                      ? colorScheme.primary
                      : isFocused
                          ? colorScheme.outline
                          : colorScheme.outlineVariant,
                  width: isSelected || isFocused ? 2 : 1,
                ),
                borderRadius: BorderRadius.circular(4),
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.insert_drive_file,
                        size: 16,
                        color: colorScheme.onSurfaceVariant,
                      ),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Text(
                          fileName,
                          style: TextStyle(
                            fontSize: 11,
                            color: isSelected
                                ? colorScheme.onPrimaryContainer
                                : colorScheme.onSurface,
                          ),
                          overflow: TextOverflow.ellipsis,
                          maxLines: 1,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${_formatFileSize(fileStat.size)} • ${_formatDate(fileStat.modified)}',
                    style: TextStyle(
                      fontSize: 9,
                      color: isSelected
                          ? colorScheme.onPrimaryContainer
                          : colorScheme.onSurfaceVariant,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
          );

          // Only use Draggable on desktop
          if (!Platform.isAndroid && !Platform.isIOS) {
            return Draggable<Set<int>>(
              data: isSelected ? _selectedFileIndices : {index},
              feedback: Material(
                elevation: 4,
                child: Container(
                  padding: const EdgeInsets.all(8),
                  color: colorScheme.primaryContainer,
                  child: Text(
                    isSelected
                        ? '${_selectedFileIndices.length} files'
                        : fileName,
                    style: TextStyle(
                        fontSize: 12, color: colorScheme.onPrimaryContainer),
                  ),
                ),
              ),
              child: fileCard,
            );
          } else {
            return fileCard;
          }
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isPhone = MediaQuery.of(context).size.width < 600;
    final gridColumns = _getGridColumns();
    final colorScheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('File Sorter'),
        backgroundColor: colorScheme.surfaceVariant,
        foregroundColor: colorScheme.onSurfaceVariant,
        actions: [
          // View toggle button
          if (!Platform.isAndroid && !Platform.isIOS)
            IconButton(
              icon: Icon(_useDetailView ? Icons.grid_view : Icons.view_list),
              onPressed: () {
                setState(() {
                  _useDetailView = !_useDetailView;
                });
              },
              tooltip: _useDetailView ? 'Grid View' : 'Detail View',
            ),
          if (_isLongPressMode)
            TextButton(
              onPressed: () {
                setState(() {
                  _selectedFileIndices.clear();
                  _isLongPressMode = false;
                });
              },
              child: Text('Cancel',
                  style: TextStyle(color: colorScheme.onSurfaceVariant)),
            ),
          if (_selectedFileIndices.isNotEmpty)
            IconButton(
              icon: const Icon(Icons.select_all),
              onPressed: () {
                setState(() {
                  _selectedFileIndices =
                      Set.from(List.generate(_files.length, (i) => i));
                });
              },
            ),
        ],
      ),
      body: Column(
        children: [
          // Source Directory Section
          Container(
            padding: const EdgeInsets.all(16),
            color: colorScheme.surfaceVariant.withOpacity(0.3),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    ElevatedButton.icon(
                      onPressed: _selectSourceDirectory,
                      icon: const Icon(Icons.folder_open),
                      label:
                          Text(isPhone ? 'Select' : 'Select Source Directory'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: colorScheme.primary,
                        foregroundColor: colorScheme.onPrimary,
                      ),
                    ),
                    const SizedBox(width: 16),
                    if (_sourceDirectory != null)
                      Expanded(
                        child: Text(
                          path.basename(_sourceDirectory!),
                          style: const TextStyle(fontWeight: FontWeight.bold),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                ),
                Row(
                  children: [
                    if (_selectedFileIndices.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 8, right: 16),
                        child: Text(
                          '${_selectedFileIndices.length} file(s) selected',
                          style: TextStyle(color: colorScheme.primary),
                        ),
                      ),
                    if (_files.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(
                          '${_files.length} files total',
                          style: TextStyle(color: colorScheme.onSurfaceVariant),
                        ),
                      ),
                    if (!Platform.isAndroid && !Platform.isIOS)
                      Padding(
                        padding: const EdgeInsets.only(top: 8, left: 16),
                        child: Text(
                          'Ctrl+D: Toggle view | Arrows: Navigate | Shift+Arrows: Select range',
                          style: TextStyle(
                              color: colorScheme.onSurfaceVariant,
                              fontSize: 11),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
          // Files Display - Detail View or Grid
          Expanded(
            flex: 3,
            child: _sourceDirectory == null
                ? Center(
                    child: Text(
                      'Select a source directory to view files',
                      style: TextStyle(color: colorScheme.onSurfaceVariant),
                    ),
                  )
                : _files.isEmpty
                    ? Center(
                        child: Text(
                          'No files in selected directory',
                          style: TextStyle(color: colorScheme.onSurfaceVariant),
                        ),
                      )
                    : Focus(
                        focusNode: _listFocusNode,
                        autofocus: true,
                        canRequestFocus: true,
                        onKeyEvent: _handleListKeyEvent,
                        child: _useDetailView &&
                                !Platform.isAndroid &&
                                !Platform.isIOS
                            ? _buildDetailView()
                            : _buildGridView(gridColumns, isPhone),
                      ),
          ),
          const Divider(thickness: 2),
          // Target Directories Section
          Container(
            height: isPhone ? 150 : 200,
            padding: const EdgeInsets.all(16),
            color: colorScheme.surfaceVariant.withOpacity(0.2),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Target Directories',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        color: colorScheme.onSurface,
                      ),
                    ),
                    if (_selectedFileIndices.isNotEmpty &&
                        (Platform.isAndroid || Platform.isIOS))
                      Text(
                        'Tap a folder to move files',
                        style: TextStyle(
                            fontSize: 12, color: colorScheme.onSurfaceVariant),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                Expanded(
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    children: [
                      // Add button
                      Card(
                        color: colorScheme.secondaryContainer,
                        child: InkWell(
                          onTap: _addTargetDirectory,
                          child: Container(
                            width: isPhone ? 120 : 150,
                            padding: const EdgeInsets.all(16),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(
                                  Icons.add_circle_outline,
                                  size: isPhone ? 36 : 48,
                                  color: colorScheme.onSecondaryContainer,
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  isPhone ? 'Add' : 'Add Directory',
                                  style: TextStyle(
                                      color: colorScheme.onSecondaryContainer),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      // Target directory cards
                      ..._targetDirectories.asMap().entries.map((entry) {
                        final index = entry.key;
                        final targetDir = entry.value;
                        final dirName = path.basename(targetDir);

                        Widget card = Card(
                          elevation: 2,
                          color: colorScheme.tertiaryContainer,
                          child: InkWell(
                            onTap: (Platform.isAndroid || Platform.isIOS) &&
                                    _selectedFileIndices.isNotEmpty
                                ? () => _moveFilesToTarget(targetDir)
                                : null,
                            child: Container(
                              width: isPhone ? 140 : 180,
                              padding: const EdgeInsets.all(16),
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Row(
                                    mainAxisAlignment: MainAxisAlignment.end,
                                    children: [
                                      InkWell(
                                        onTap: () =>
                                            _removeTargetDirectory(index),
                                        child: Icon(
                                          Icons.close,
                                          size: 16,
                                          color:
                                              colorScheme.onTertiaryContainer,
                                        ),
                                      ),
                                    ],
                                  ),
                                  Icon(
                                    Icons.folder,
                                    size: isPhone ? 36 : 48,
                                    color: colorScheme.tertiary,
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    dirName,
                                    style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 12,
                                      color: colorScheme.onTertiaryContainer,
                                    ),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );

                        // Only use DragTarget on desktop
                        if (!Platform.isAndroid && !Platform.isIOS) {
                          return Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: DragTarget<Set<int>>(
                              onAcceptWithDetails: (details) {
                                final indices = details.data;
                                setState(() {
                                  _selectedFileIndices = indices;
                                });
                                _moveFilesToTarget(targetDir);
                              },
                              builder: (context, candidateData, rejectedData) {
                                final isHovering = candidateData.isNotEmpty;

                                return Card(
                                  color: isHovering
                                      ? colorScheme.primaryContainer
                                      : colorScheme.tertiaryContainer,
                                  elevation: isHovering ? 8 : 2,
                                  child: Container(
                                    width: 180,
                                    padding: const EdgeInsets.all(16),
                                    child: Column(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: [
                                        Row(
                                          mainAxisAlignment:
                                              MainAxisAlignment.end,
                                          children: [
                                            InkWell(
                                              onTap: () =>
                                                  _removeTargetDirectory(index),
                                              child: Icon(
                                                Icons.close,
                                                size: 16,
                                                color: isHovering
                                                    ? colorScheme
                                                        .onPrimaryContainer
                                                    : colorScheme
                                                        .onTertiaryContainer,
                                              ),
                                            ),
                                          ],
                                        ),
                                        Icon(
                                          Icons.folder,
                                          size: 48,
                                          color: isHovering
                                              ? colorScheme.primary
                                              : colorScheme.tertiary,
                                        ),
                                        const SizedBox(height: 8),
                                        Text(
                                          dirName,
                                          style: TextStyle(
                                            fontWeight: FontWeight.bold,
                                            color: isHovering
                                                ? colorScheme.onPrimaryContainer
                                                : colorScheme
                                                    .onTertiaryContainer,
                                          ),
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                        if (isHovering)
                                          Text(
                                            'Drop to move here',
                                            style: TextStyle(
                                              color: colorScheme.primary,
                                              fontSize: 12,
                                              fontWeight: FontWeight.bold,
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                );
                              },
                            ),
                          );
                        } else {
                          return Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: card,
                          );
                        }
                      }).toList(),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// Android Directory Picker Dialog
class _AndroidDirectoryPicker extends StatelessWidget {
  final List<String> commonDirs = [
    '/storage/emulated/0/Download',
    '/storage/emulated/0/Documents',
    '/storage/emulated/0/Pictures',
    '/storage/emulated/0/DCIM',
    '/storage/emulated/0/Movies',
    '/storage/emulated/0/Music',
    '/storage/emulated/0',
  ];

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Select Directory'),
      content: SizedBox(
        width: double.maxFinite,
        child: ListView.builder(
          shrinkWrap: true,
          itemCount: commonDirs.length,
          itemBuilder: (context, index) {
            final dir = commonDirs[index];
            final name = path.basename(dir).isEmpty
                ? 'Internal Storage'
                : path.basename(dir);
            return ListTile(
              leading: const Icon(Icons.folder),
              title: Text(name),
              subtitle: Text(dir, style: const TextStyle(fontSize: 10)),
              onTap: () => Navigator.pop(context, dir),
            );
          },
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
      ],
    );
  }
}

// Path Input Dialog for Linux without zenity
class _PathInputDialog extends StatefulWidget {
  final String title;
  final String initialPath;

  const _PathInputDialog({
    required this.title,
    required this.initialPath,
  });

  @override
  State<_PathInputDialog> createState() => _PathInputDialogState();
}

class _PathInputDialogState extends State<_PathInputDialog> {
  late TextEditingController _controller;
  bool _exists = false;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialPath);
    _checkDirectory();
  }

  Future<void> _checkDirectory() async {
    final exists = await Directory(_controller.text).exists();
    setState(() {
      _exists = exists;
    });
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            controller: _controller,
            decoration: InputDecoration(
              labelText: 'Directory Path',
              helperText:
                  _exists ? 'Directory exists ✓' : 'Directory not found',
              helperStyle: TextStyle(
                color: _exists ? Colors.green : Colors.red,
              ),
              prefixIcon: const Icon(Icons.folder),
            ),
            onChanged: (value) => _checkDirectory(),
          ),
          const SizedBox(height: 8),
          Text(
            'Example: ${Platform.isWindows ? 'C:\\Users\\YourName\\Documents' : '/home/username/Documents'}',
            style: TextStyle(fontSize: 12, color: Colors.grey[600]),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed:
              _exists ? () => Navigator.pop(context, _controller.text) : null,
          child: const Text('Select'),
        ),
      ],
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }
}
