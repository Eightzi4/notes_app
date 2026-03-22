import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_quill/flutter_quill.dart' as quill; 
import '../main.dart';
import 'editor_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  String _searchQuery = '';

  Future<void> _createNewNote() async {
    final docRef = await FirebaseFirestore.instance.collection('notes').add({
      'title': '',
      'icon': '📄',
      'isPinned': false,
      'content': '[{"insert":"\\n"}]',
      'updatedAt': FieldValue.serverTimestamp(),
    });

    if (mounted) {
      Navigator.push(context, MaterialPageRoute(builder: (_) => EditorScreen(noteId: docRef.id)));
    }
  }

  Future<void> _togglePin(DocumentSnapshot note) async {
    final data = note.data() as Map<String, dynamic>;
    final isCurrentlyPinned = data['isPinned'] ?? false;
    await note.reference.update({'isPinned': !isCurrentlyPinned});
  }

  Future<void> _duplicateNote(DocumentSnapshot note) async {
    final data = note.data() as Map<String, dynamic>;
    await FirebaseFirestore.instance.collection('notes').add({
      'title': '${data['title']} (Copy)',
      'icon': data['icon'] ?? '📄',
      'isPinned': false,
      'content': data['content'],
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  Future<void> _deleteNote(DocumentSnapshot note) async {
    await showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete Note?'),
        content: const Text('This action cannot be undone.'),
        actions:[
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () {
              note.reference.delete();
              Navigator.pop(context);
            },
            child: const Text('Delete'),
          )
        ],
      )
    );
  }

  String _formatDate(Timestamp? timestamp) {
    if (timestamp == null) return 'Saving...';
    final date = timestamp.toDate();
    final now = DateTime.now();
    final diff = now.difference(date);
    
    if (diff.inDays == 0) return 'Today, ${date.hour}:${date.minute.toString().padLeft(2, '0')}';
    if (diff.inDays == 1) return 'Yesterday';
    return '${date.day}. ${date.month}. ${date.year}';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('My Notes', style: TextStyle(fontWeight: FontWeight.bold)),
        actions:[
          ValueListenableBuilder<ThemeMode>(
            valueListenable: SyncedNotesApp.themeNotifier,
            builder: (context, mode, _) {
              return IconButton(
                icon: Icon(mode == ThemeMode.light ? Icons.dark_mode : Icons.light_mode),
                onPressed: () {
                  final newMode = mode == ThemeMode.light ? ThemeMode.dark : ThemeMode.light;
                  SyncedNotesApp.themeNotifier.value = newMode;
                  // --- SAVE PREFERENCE TO DATABASE ---
                  FirebaseFirestore.instance.collection('settings').doc('app_prefs').set({
                    'isDarkMode': newMode == ThemeMode.dark
                  }, SetOptions(merge: true));
                },
              );
            }
          )
        ],
      ),
      body: Column(
        children:[
          // --- THE NEW GRAY BUTTON ---
          Padding(
            padding: const EdgeInsets.only(left: 16, right: 16, top: 16, bottom: 8),
            child: ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: Theme.of(context).colorScheme.surfaceContainerHighest,
                foregroundColor: Theme.of(context).colorScheme.onSurface,
                minimumSize: const Size(double.infinity, 56),
                elevation: 0,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              icon: const Icon(Icons.add),
              label: const Text('Create New Note', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
              onPressed: _createNewNote,
            ),
          ),
          
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 8.0),
            child: TextField(
              onChanged: (val) => setState(() => _searchQuery = val),
              decoration: InputDecoration(
                hintText: 'Search notes and content...',
                prefixIcon: const Icon(Icons.search),
                filled: true,
                fillColor: Theme.of(context).colorScheme.surface,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(30),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
          ),
          
          Expanded(
            child: StreamBuilder<QuerySnapshot>(
              stream: FirebaseFirestore.instance.collection('notes').orderBy('updatedAt', descending: true).snapshots(),
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) return const Center(child: CircularProgressIndicator());
                if (!snapshot.hasData || snapshot.data!.docs.isEmpty) return const Center(child: Text("No notes found."));

                var docs = snapshot.data!.docs.where((doc) {
                  final data = doc.data() as Map<String, dynamic>;
                  final title = data['title']?.toString().toLowerCase() ?? '';
                  String contentText = '';
                  if (data.containsKey('content')) {
                    try {
                      final deltaJson = jsonDecode(data['content']);
                      contentText = quill.Document.fromJson(deltaJson).toPlainText().toLowerCase();
                    } catch (_) {
                      contentText = data['content'].toString().toLowerCase();
                    }
                  }
                  final query = _searchQuery.toLowerCase();
                  return title.contains(query) || contentText.contains(query);
                }).toList();

                docs.sort((a, b) {
                  final aPinned = (a.data() as Map<String, dynamic>)['isPinned'] ?? false;
                  final bPinned = (b.data() as Map<String, dynamic>)['isPinned'] ?? false;
                  if (aPinned && !bPinned) return -1;
                  if (!aPinned && bPinned) return 1;
                  return 0; 
                });

                if (docs.isEmpty) return const Center(child: Text("No notes match your search."));

                return ListView.separated(
                  padding: const EdgeInsets.only(left: 12, right: 12, bottom: 20),
                  itemCount: docs.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 4),
                  itemBuilder: (context, index) {
                    final note = docs[index];
                    final data = note.data() as Map<String, dynamic>;
                    final isPinned = data['isPinned'] ?? false;
                    final title = (data['title'] == null || data['title'].isEmpty) ? 'Untitled' : data['title'];
                    
                    // CALCULATE FILE SIZE
                    final byteSize = utf8.encode(data['content'] ?? '').length;
                    final sizeString = (byteSize / 1024).toStringAsFixed(1);

                    return Card(
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                        side: BorderSide(color: Theme.of(context).colorScheme.outlineVariant.withValues(alpha: 0.3)),
                      ),
                      child: ListTile(
                        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                        leading: Text(data['icon'] ?? '📄', style: const TextStyle(fontSize: 24)),
                        title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
                        subtitle: Text("Edited ${_formatDate(data['updatedAt'])}"),
                        onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => EditorScreen(noteId: note.id))),
                        
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children:[
                            if (isPinned) const Icon(Icons.push_pin, size: 16, color: Colors.orange),
                            PopupMenuButton<String>(
                              icon: const Icon(Icons.more_vert),
                              onSelected: (value) {
                                if (value == 'pin') _togglePin(note);
                                if (value == 'duplicate') _duplicateNote(note);
                                if (value == 'delete') _deleteNote(note);
                              },
                              itemBuilder: (context) =>[
                                // --- THE NOTE SIZE DISPLAY ---
                                PopupMenuItem(enabled: false, child: Text('Size: $sizeString KB', style: const TextStyle(color: Colors.grey, fontSize: 12))),
                                const PopupMenuDivider(),
                                PopupMenuItem(value: 'pin', child: ListTile(leading: Icon(isPinned ? Icons.push_pin_outlined : Icons.push_pin), title: Text(isPinned ? 'Unpin' : 'Pin'), contentPadding: EdgeInsets.zero)),
                                const PopupMenuItem(value: 'duplicate', child: ListTile(leading: Icon(Icons.copy), title: Text('Duplicate'), contentPadding: EdgeInsets.zero)),
                                const PopupMenuDivider(),
                                const PopupMenuItem(value: 'delete', child: ListTile(leading: Icon(Icons.delete, color: Colors.red), title: Text('Delete', style: TextStyle(color: Colors.red)), contentPadding: EdgeInsets.zero)),
                              ],
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}