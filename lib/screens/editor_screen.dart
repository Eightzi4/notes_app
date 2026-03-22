import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:flutter_quill_extensions/flutter_quill_extensions.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:image_picker/image_picker.dart';

final Map<String, Uint8List> _base64ImageCache = {};

// Helper class to pass multiple stats into our ValueNotifier
class NoteStats {
  final int bytes;
  final int words;
  NoteStats({required this.bytes, required this.words});
}

class EditorScreen extends StatefulWidget {
  final String noteId;
  const EditorScreen({super.key, required this.noteId});

  @override
  State<EditorScreen> createState() => _EditorScreenState();
}

class _EditorScreenState extends State<EditorScreen> {
  late QuillController _controller;
  late TextEditingController _titleController;
  late TextEditingController _iconController;
  
  bool _isLoading = true;
  bool _isReadOnly = false; // --- NEW: READING MODE TOGGLE ---
  Timer? _debounceTimer;
  String _lastEdited = '';

  final ValueNotifier<NoteStats> _statsNotifier = ValueNotifier<NoteStats>(NoteStats(bytes: 0, words: 0));
  final int _maxBytes = 1048576; 

  @override
  void initState() {
    super.initState();
    _controller = QuillController.basic();
    _titleController = TextEditingController();
    _iconController = TextEditingController(text: '📄');
    _loadNote();
  }

  Future<void> _loadNote() async {
    final doc = await FirebaseFirestore.instance.collection('notes').doc(widget.noteId).get();
    if (!mounted) return;

    if (doc.exists) {
      final data = doc.data()!;
      _titleController.text = data['title'] ?? '';
      _iconController.text = data['icon'] ?? '📄';
      
      if (data['updatedAt'] != null) {
        final date = (data['updatedAt'] as Timestamp).toDate();
        _lastEdited = 'Last edited: ${date.day}.${date.month} at ${date.hour}:${date.minute.toString().padLeft(2, '0')}';
      }
      
      if (data.containsKey('content')) {
        final jsonString = data['content'];
        _controller.document = Document.fromJson(jsonDecode(jsonString));
        
        final plainText = _controller.document.toPlainText().trim();
        final words = plainText.isEmpty ? 0 : plainText.split(RegExp(r'\s+')).length;
        _statsNotifier.value = NoteStats(bytes: utf8.encode(jsonString).length, words: words);
      }
    }
    setState(() => _isLoading = false);
    _controller.document.changes.listen((_) => _onTextChanged());
  }

  void _onTextChanged() {
    final deltaJson = jsonEncode(_controller.document.toDelta().toJson());
    final plainText = _controller.document.toPlainText().trim();
    final words = plainText.isEmpty ? 0 : plainText.split(RegExp(r'\s+')).length;
    
    _statsNotifier.value = NoteStats(bytes: utf8.encode(deltaJson).length, words: words);

    if (_debounceTimer?.isActive ?? false) _debounceTimer!.cancel();
    _debounceTimer = Timer(const Duration(milliseconds: 1500), _saveNote);
  }

  Future<void> _saveNote() async {
    await FirebaseFirestore.instance.collection('notes').doc(widget.noteId).update({
      'title': _titleController.text,
      'icon': _iconController.text,
      'content': jsonEncode(_controller.document.toDelta().toJson()),
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  Future<void> _insertBase64Image() async {
    final picker = ImagePicker();
    final XFile? image = await picker.pickImage(source: ImageSource.gallery, maxWidth: 600, imageQuality: 50);
    if (image == null) return; 

    final bytes = await image.readAsBytes();
    if (bytes.length > 700000) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Image is too large!'), backgroundColor: Colors.red));
      return;
    }

    final base64Image = base64Encode(bytes);
    final mimeType = image.mimeType ?? 'image/jpeg';
    final index = _controller.selection.baseOffset;
    final length = _controller.selection.extentOffset - index;
    
    _controller.replaceText(index, length, BlockEmbed.image('data:$mimeType;base64,$base64Image'), null);
    _controller.updateSelection(TextSelection.collapsed(offset: index + 1), ChangeSource.local);
  }

  // --- NEW: VIDEO LINK DIALOG ---
  Future<void> _insertVideoLink() async {
    final urlController = TextEditingController();
    await showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Insert Video Link'),
        content: TextField(
          controller: urlController,
          decoration: const InputDecoration(
            hintText: 'YouTube, Vimeo, etc...',
            border: OutlineInputBorder(),
            prefixIcon: Icon(Icons.link),
          ),
        ),
        actions:[
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(
            onPressed: () {
              final url = urlController.text.trim();
              if (url.isNotEmpty) {
                final index = _controller.selection.baseOffset;
                final length = _controller.selection.extentOffset - index;
                _controller.replaceText(index, length, BlockEmbed.video(url), null);
                _controller.updateSelection(TextSelection.collapsed(offset: index + 1), ChangeSource.local);
              }
              Navigator.pop(context);
            },
            child: const Text('Insert'),
          ),
        ],
      ),
    );
  }

  Future<void> _pickIcon() async {
    if (_isReadOnly) return; // Don't allow changing icon in Read-Only mode
    
    final List<String> emojis =[
      '📄', '🔥', '⭐️', '💡', '🚀', '📌', '🎉', '📚', '✅', '❤️',
      '🎓', '📝', '💻', '🎨', '🎵', '⚽️', '🍔', '🍕', '☕️', '🐶',
      '🌎', '☀️', '🌙', '🌈', '🍎', '🍉', '🚗', '✈️', '🏝️', '🏠',
      '💰', '💸', '🎁', '🔑', '🔒', '🛡️', '⚙️', '🔨', '🎈', '🛒'
    ];
    
    final selected = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Pick an Icon'),
        content: SizedBox(
          width: 320,
          child: GridView.builder(
            shrinkWrap: true,
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 5),
            itemCount: emojis.length,
            itemBuilder: (context, index) => InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: () => Navigator.pop(context, emojis[index]),
              child: Center(child: Text(emojis[index], style: const TextStyle(fontSize: 28))),
            ),
          ),
        ),
      ),
    );

    if (selected != null && mounted) {
      setState(() => _iconController.text = selected);
      _onTextChanged();
    }
  }

  Future<void> _showCustomFontSizeDialog() async {
    final sizeController = TextEditingController();
    final List<double> standardSizes =[8, 10, 12, 14, 16, 18, 20, 24, 32, 48];

    await showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Font Size'),
        content: SizedBox(
          width: 300,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children:[
              TextField(
                controller: sizeController,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Custom Size', border: OutlineInputBorder(), prefixIcon: Icon(Icons.format_size)),
                onSubmitted: (val) {
                  final size = double.tryParse(val);
                  if (size != null && size > 0) _controller.formatSelection(Attribute.fromKeyValue('size', size.toString()));
                  Navigator.pop(context);
                },
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 8, runSpacing: 8, alignment: WrapAlignment.center,
                children: standardSizes.map((size) => ActionChip(
                  label: Text(size.toInt().toString()),
                  onPressed: () {
                    _controller.formatSelection(Attribute.fromKeyValue('size', size.toString()));
                    Navigator.pop(context);
                  },
                )).toList(),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  void dispose() {
    _debounceTimer?.cancel();
    _controller.dispose();
    _titleController.dispose();
    _iconController.dispose();
    _statsNotifier.dispose(); 
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) return const Scaffold(body: Center(child: CircularProgressIndicator()));

    return Scaffold(
      appBar: AppBar(
        title: Text(_lastEdited, style: const TextStyle(fontSize: 12, color: Colors.grey)),
        centerTitle: true,
        actions:[
          // --- NEW: READING MODE TOGGLE ---
          IconButton(
            icon: Icon(_isReadOnly ? Icons.lock : Icons.lock_open, color: _isReadOnly ? Colors.deepPurple : null),
            tooltip: _isReadOnly ? 'Unlock to Edit' : 'Lock Note (Read Only)',
            onPressed: () {
              setState(() => _isReadOnly = !_isReadOnly);
              // Hide keyboard if switching to read-only
              if (_isReadOnly) FocusScope.of(context).unfocus();
            },
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: Column(
        children:[
          // --- HIDE TOOLBAR IF READ-ONLY ---
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 200),
            transitionBuilder: (child, animation) => SizeTransition(sizeFactor: animation, child: child),
            child: _isReadOnly 
                ? const SizedBox.shrink() 
                : Column(
                    children:[
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4.0, horizontal: 16.0),
                        child: QuillSimpleToolbar(
                          controller: _controller,
                          config: QuillSimpleToolbarConfig(
                            multiRowsDisplay: false, 
                            showFontFamily: false, 
                            showFontSize: false, 
                            showSearchButton: false,
                            
                            // RESTORED FORMATTING OPTIONS
                            showUndo: true, showRedo: true,
                            showBoldButton: true, showItalicButton: true, showUnderLineButton: true, showStrikeThrough: true,
                            showSubscript: true, showSuperscript: true, // Requested missing options
                            showColorButton: true, showBackgroundColorButton: true,
                            showAlignmentButtons: true, showIndent: true, // Restored formatting
                            showListBullets: true, showListNumbers: true, showListCheck: true,
                            showQuote: true, showCodeBlock: true, showHeaderStyle: true,
                            showLink: true, showClearFormat: true, // Restored Link & Clear
                            
                            customButtons:[
                              QuillToolbarCustomButtonOptions(icon: const Icon(Icons.format_size), tooltip: 'Font Size', onPressed: _showCustomFontSizeDialog),
                              QuillToolbarCustomButtonOptions(icon: const Icon(Icons.image), tooltip: 'Insert Local Image', onPressed: _insertBase64Image),
                              QuillToolbarCustomButtonOptions(icon: const Icon(Icons.movie), tooltip: 'Insert Video Link', onPressed: _insertVideoLink),
                            ],
                          ),
                        ),
                      ),
                      Divider(height: 1, thickness: 1, color: Theme.of(context).colorScheme.outlineVariant.withValues(alpha: 0.3)),
                    ],
                  ),
          ),
          
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children:[
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children:[
                      GestureDetector(
                        onTap: _pickIcon,
                        child: Container(
                          height: 60, width: 60, alignment: Alignment.center,
                          decoration: BoxDecoration(color: Theme.of(context).colorScheme.surfaceContainerHighest, borderRadius: BorderRadius.circular(8)),
                          child: Text(_iconController.text, style: const TextStyle(fontSize: 34)),
                        ),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: TextField(
                          controller: _titleController,
                          readOnly: _isReadOnly, // Disable title editing if locked
                          style: const TextStyle(fontSize: 32, fontWeight: FontWeight.w900),
                          decoration: const InputDecoration(border: InputBorder.none, hintText: 'Untitled Note'),
                          maxLines: null,
                          onChanged: (_) => _onTextChanged(),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),
                  
                  QuillEditor.basic(
                    controller: _controller,
                    config: QuillEditorConfig(
                      embedBuilders:[
                        ...FlutterQuillEmbeds.editorBuilders(
                          imageEmbedConfig: QuillEditorImageEmbedConfig(
                            imageProviderBuilder: (context, imageUrl) {
                              if (imageUrl.startsWith('data:image')) {
                                if (!_base64ImageCache.containsKey(imageUrl)) {
                                  final base64String = imageUrl.substring(imageUrl.indexOf(',') + 1);
                                  _base64ImageCache[imageUrl] = base64Decode(base64String);
                                }
                                return MemoryImage(_base64ImageCache[imageUrl]!);
                              }
                              return null; 
                            },
                          ),
                        ),
                        if (kIsWeb) ...FlutterQuillEmbeds.editorWebBuilders(),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),

          ValueListenableBuilder<NoteStats>(
            valueListenable: _statsNotifier,
            builder: (context, stats, child) {
              final bool isNearingLimit = stats.bytes > (_maxBytes * 0.85);
              
              return Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surface,
                  border: Border(top: BorderSide(color: Theme.of(context).colorScheme.outlineVariant.withValues(alpha: 0.3))),
                ),
                child: SafeArea(
                  child: Row(
                    children:[
                      // --- NEW: WORD COUNT DISPLAY ---
                      Icon(Icons.bar_chart, size: 16, color: Colors.grey.shade600),
                      const SizedBox(width: 6),
                      Text(
                        '${stats.words} words',
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.grey.shade600),
                      ),
                      
                      const SizedBox(width: 16),
                      
                      Expanded(
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(4),
                          child: LinearProgressIndicator(
                            value: stats.bytes / _maxBytes,
                            minHeight: 8,
                            backgroundColor: Colors.grey.shade300,
                            color: isNearingLimit ? Colors.red : Colors.deepPurple,
                          ),
                        ),
                      ),
                      const SizedBox(width: 16),
                      Text(
                        '${(stats.bytes / 1024).toStringAsFixed(1)} KB / 1024 KB',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          color: isNearingLimit ? Colors.red : Colors.grey.shade600,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}