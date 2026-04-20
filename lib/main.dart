import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_accessibility_service/flutter_accessibility_service.dart';
import 'package:flutter_accessibility_service/accessibility_event.dart';
import 'package:flutter_accessibility_service/constants.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  
  // Create and initialize the provider
  final botState = BotState();
  await botState.loadStats();

  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: botState),
      ],
      child: const AutoEngagementApp(),
    ),
  );
}

/// State Manager for the Bot properties and Accessibility Logic
class BotState extends ChangeNotifier {
  bool isBotOn = false;
  int totalLikes = 0;
  int timeSpentSeconds = 0;
  Timer? _sessionTimer;
  StreamSubscription<AccessibilityEvent>? _accessibilitySubscription;
  final Random _random = Random();

  // Flag to prevent overlapping actions
  bool _isProcessingAction = false;

  /// Load stats from local storage when app starts
  Future<void> loadStats() async {
    final prefs = await SharedPreferences.getInstance();
    totalLikes = prefs.getInt('total_likes') ?? 0;
    timeSpentSeconds = prefs.getInt('total_time') ?? 0;
    notifyListeners();
  }

  /// Save stats to local storage
  Future<void> saveStats() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt('total_likes', totalLikes);
    await prefs.setInt('total_time', timeSpentSeconds);
  }

  /// Toggle Bot ON/OFF state
  Future<void> toggleBot(BuildContext context) async {
    // 1. Ensure permissions are granted before starting
    bool isGranted = await FlutterAccessibilityService.isAccessibilityPermissionEnabled();
    if (!isGranted) {
      // Direct user to open settings and grant permission
      FlutterAccessibilityService.requestAccessibilityPermission();
      return;
    }

    isBotOn = !isBotOn;
    
    if (isBotOn) {
      _startSession();
    } else {
      _stopSession();
    }
    notifyListeners();
  }

  void _startSession() {
    // Start tracking time
    _sessionTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      timeSpentSeconds++;
      notifyListeners();
    });

    // Listen to OS Accessibility Events representing the screen UI changes
    _accessibilitySubscription = FlutterAccessibilityService.accessStream.listen((event) async {
      if (!isBotOn || _isProcessingAction) return;

      // Ensure we are processing safe events that have a window or content change
      if (event.eventType == EventType.typeWindowStateChanged ||
          event.eventType == EventType.typeWindowContentChanged) {
        
        // Let's attempt to locate a 'like' icon/button in the view tree
        final AccessibilityEvent? likeNode = _findLikeNode(event.subNodes);

        if (likeNode != null) {
          _isProcessingAction = true;

          // 1. Delay 1 to 3 seconds before liking (randomized human-like)
          int delayBeforeLike = _random.nextInt(3) + 1; // 1, 2, or 3
          await Future.delayed(Duration(seconds: delayBeforeLike));

          // 2. Click the Like Button!
          bool clicked = await FlutterAccessibilityService.performAction(
            likeNode,
            NodeAction.actionClick,
          );

          if (clicked) {
            totalLikes++;
            notifyListeners();
            await saveStats(); // Persist right after a like

            // 3. Delay slightly before scrolling out
            await Future.delayed(const Duration(milliseconds: 500));
            
            // 4. Scroll to next post
            // The performAction on an event node can scroll forward. Let's try to scroll the main event body.
            await Future.delayed(const Duration(milliseconds: 500));
            await FlutterAccessibilityService.performAction(
              event,
              NodeAction.actionScrollForward, 
            );
          }

          _isProcessingAction = false;
        }
      }
    });
  }

  void _stopSession() {
    _sessionTimer?.cancel();
    _accessibilitySubscription?.cancel();
    saveStats(); // Save on stop explicitly
  }

  /// Recursive helper to find a Like button node
  AccessibilityEvent? _findLikeNode(List<AccessibilityEvent>? nodes) {
    if (nodes == null || nodes.isEmpty) return null;

    for (var node in nodes) {
      // Some platforms use "Like", "Heart", or description/text.
      // This is a naive bot matching strategy that searches content descriptions or text wrappers.
      String text = (node.text ?? '').toLowerCase();
      String viewId = (node.nodeId ?? '').toLowerCase();

      // Check if it's explicitly bounded to be clickable and corresponds to 'like'
      if (node.isClickable == true && 
         (text.contains('like') || text.contains('heart') || viewId.contains('like') || viewId.contains('heart'))) {
        return node;
      }

      // Check children recursively
      final childMatch = _findLikeNode(node.subNodes);
      if (childMatch != null) return childMatch;
    }
    return null;
  }
}

/// The Main Application Widget
class AutoEngagementApp extends StatelessWidget {
  const AutoEngagementApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Auto Engagement Bot',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.deepPurple, brightness: Brightness.dark),
        useMaterial3: true,
      ),
      home: const DashboardScreen(),
    );
  }
}

/// Dashboard showing controls and stats
class DashboardScreen extends StatelessWidget {
  const DashboardScreen({super.key});

  /// Format seconds to mm:ss
  String formatDuration(int totalSeconds) {
    int minutes = totalSeconds ~/ 60;
    int seconds = totalSeconds % 60;
    return '${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final botState = context.watch<BotState>();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Bot Dashboard'),
        centerTitle: true,
      ),
      body: Padding(
        padding: const EdgeInsets.all(24.0),
        child: Column(
          children: [
            const Text(
              'Automates liking external posts. Requires accessibility permission to view screen and perform gestures.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.grey),
            ),
            const SizedBox(height: 40),
            
            // Statistics Card
            Container(
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                color: Theme.of(context).cardColor,
                borderRadius: BorderRadius.circular(16),
                boxShadow: const [
                  BoxShadow(color: Colors.black26, blurRadius: 10, offset: Offset(0, 5))
                ],
              ),
              child: Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('Total Likes', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                      AnimatedSwitcher(
                        duration: const Duration(milliseconds: 300),
                        child: Text(
                          '${botState.totalLikes}',
                          key: ValueKey(botState.totalLikes),
                          style: const TextStyle(fontSize: 32, color: Colors.pinkAccent, fontWeight: FontWeight.bold),
                        ),
                      ),
                    ],
                  ),
                  const Divider(height: 32),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('Session Time', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                      Text(
                        formatDuration(botState.timeSpentSeconds),
                        style: const TextStyle(fontSize: 24, color: Colors.lightBlueAccent, fontWeight: FontWeight.bold),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            
            const Spacer(),
            
            // Control Button
            GestureDetector(
              onTap: () => botState.toggleBot(context),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 300),
                width: 200,
                height: 200,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: botState.isBotOn ? Colors.redAccent.withOpacity(0.8) : Colors.greenAccent.withOpacity(0.8),
                  boxShadow: [
                    BoxShadow(
                      color: botState.isBotOn ? Colors.redAccent.withOpacity(0.5) : Colors.greenAccent.withOpacity(0.5),
                      blurRadius: 30,
                      spreadRadius: 10,
                    )
                  ],
                ),
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        botState.isBotOn ? Icons.stop_rounded : Icons.play_arrow_rounded,
                        size: 64,
                        color: Colors.white,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        botState.isBotOn ? "STOP\nAuto Mode" : "START\nAuto Mode",
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 48),
          ],
        ),
      ),
    );
  }
}
