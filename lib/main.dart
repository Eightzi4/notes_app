import 'package:flutter/material.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'firebase_options.dart';
import 'screens/home_screen.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  
  await Firebase.initializeApp(
    options: DefaultFirebaseOptions.currentPlatform,
  );

  // --- FETCH SAVED THEME FROM DATABASE ---
  bool isDark = false;
  try {
    final prefs = await FirebaseFirestore.instance.collection('settings').doc('app_prefs').get();
    if (prefs.exists) isDark = prefs.data()?['isDarkMode'] ?? false;
  } catch (_) {}
  
  SyncedNotesApp.themeNotifier.value = isDark ? ThemeMode.dark : ThemeMode.light;
  
  runApp(const SyncedNotesApp());
}

class SyncedNotesApp extends StatelessWidget {
  const SyncedNotesApp({super.key});

  static final ValueNotifier<ThemeMode> themeNotifier = ValueNotifier(ThemeMode.light);

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: themeNotifier,
      builder: (context, currentMode, _) {
        return MaterialApp(
          title: 'Synced Notes',
          themeMode: currentMode,
          
          theme: ThemeData(
            brightness: Brightness.light,
            scaffoldBackgroundColor: const Color(0xFFF4F5F7), 
            colorScheme: const ColorScheme.light(
              surface: Colors.white,
              primary: Colors.deepPurple,
              onSurface: Color(0xFF2C2C2C), 
            ),
            appBarTheme: const AppBarTheme(backgroundColor: Color(0xFFF4F5F7), elevation: 0, scrolledUnderElevation: 1),
            useMaterial3: true,
          ),
          
          darkTheme: ThemeData(
            brightness: Brightness.dark,
            scaffoldBackgroundColor: const Color(0xFF181818), 
            colorScheme: const ColorScheme.dark(
              surface: Color(0xFF222222), 
              primary: Colors.deepPurpleAccent,
              onSurface: Color(0xFFE0E0E0), 
            ),
            appBarTheme: const AppBarTheme(backgroundColor: Color(0xFF181818), elevation: 0, scrolledUnderElevation: 1),
            useMaterial3: true,
          ),

          localizationsDelegates: const[
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
            FlutterQuillLocalizations.delegate,
          ],
          supportedLocales: const[Locale('en', 'US')],
          home: const HomeScreen(),
        );
      }
    );
  }
}