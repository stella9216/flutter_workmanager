import 'dart:async'; // Import Completer
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:workmanager/workmanager.dart';

// ---------- Notifications ----------
final FlutterLocalNotificationsPlugin notificationsPlugin =
    FlutterLocalNotificationsPlugin();

int notificationId = 1001;
const String channelId = 'upload_progress_channel';
const String channelName = 'Upload Progress';

@pragma('vm:entry-point')
void callbackDispatcher() {
  Workmanager().executeTask((taskName, inputData) async {
    print("Executing task: $taskName");

    // Initialize notifications inside the background task
    const AndroidInitializationSettings initializationSettingsAndroid =
        AndroidInitializationSettings('@mipmap/ic_launcher');
    const DarwinInitializationSettings initializationSettingsDarwin =
        DarwinInitializationSettings();
    const InitializationSettings initializationSettings =
        InitializationSettings(
          android: initializationSettingsAndroid,
          iOS: initializationSettingsDarwin,
        );
    await notificationsPlugin.initialize(initializationSettings);

    if (taskName == 'uploadMediaTask') {
      try {
        final filePath = inputData!['filePath'] as String;
        final uploadUrl = inputData['uploadUrl'] as String;

        print('here: $filePath $uploadUrl');
        File file = File(filePath);

        // Show initial notification
        await notificationsPlugin.show(
          notificationId,
          'Uploading Media',
          'Starting upload...',
          const NotificationDetails(
            android: AndroidNotificationDetails(
              channelId,
              channelName,
              channelDescription: 'Shows progress of ongoing media uploads.',
              importance: Importance.low,
              priority: Priority.low,
              showProgress: true,
              maxProgress: 100,
              progress: 0,
              ongoing: true,
            ),
          ),
        );

        final uri = Uri.parse(uploadUrl);
        final request = http.MultipartRequest('POST', uri);
        request.files.add(await http.MultipartFile.fromPath('file', file.path));

        final totalBytes = file.lengthSync();
        int bytesSent = 0;

        // Use a Completer to manage the task's completion state.
        final completer = Completer<bool>();

        request
            .send()
            .then((response) {
              response.stream.listen(
                (List<int> chunk) {
                  bytesSent += chunk.length;
                  final progress = ((bytesSent / totalBytes) * 100).toInt();
                  debugPrint('Progress: $progress');

                  notificationsPlugin.show(
                    notificationId,
                    'Uploading Media',
                    'Progress: $progress%',
                    NotificationDetails(
                      android: AndroidNotificationDetails(
                        channelId,
                        channelName,
                        channelDescription:
                            'Shows progress of ongoing media uploads.',
                        importance: Importance.low,
                        priority: Priority.low,
                        showProgress: true,
                        maxProgress: 100,
                        progress: progress,
                        ongoing: true,
                      ),
                    ),
                  );
                },
                onDone: () async {
                  if (response.statusCode == 200) {
                    print('Upload successful!');
                    await notificationsPlugin.show(
                      notificationId,
                      'Upload Complete',
                      'Your file has been uploaded successfully.',
                      const NotificationDetails(
                        android: AndroidNotificationDetails(
                          channelId,
                          channelName,
                          channelDescription:
                              'Shows progress of ongoing media uploads.',
                          importance: Importance.high,
                          priority: Priority.high,
                          ongoing: false,
                        ),
                      ),
                    );
                    completer.complete(true); // Task succeeded
                  } else {
                    print('Upload failed with status: ${response.statusCode}');
                    await notificationsPlugin.show(
                      notificationId,
                      'Upload Failed',
                      'Could not upload the file.',
                      const NotificationDetails(
                        android: AndroidNotificationDetails(
                          channelId,
                          channelName,
                          channelDescription:
                              'Shows progress of ongoing media uploads.',
                          importance: Importance.high,
                          priority: Priority.high,
                          ongoing: false,
                        ),
                      ),
                    );
                    completer.complete(false); // Task failed
                  }
                },
                onError: (e) async {
                  print('Error during background upload: $e');
                  await notificationsPlugin.show(
                    notificationId,
                    'Upload Failed',
                    'An error occurred: $e',
                    const NotificationDetails(
                      android: AndroidNotificationDetails(
                        channelId,
                        channelName,
                        channelDescription:
                            'Shows progress of ongoing media uploads.',
                        importance: Importance.high,
                        priority: Priority.high,
                        ongoing: false,
                      ),
                    ),
                  );
                  completer.complete(false); // Task failed
                },
              );
            })
            .catchError((e) {
              print('Error sending request: $e');
              completer.complete(false);
            });

        return completer.future; // Return the Completer's future
      } catch (e) {
        print('Error during background upload: $e');
        return Future.value(false);
      }
    }
    return Future.value(true);
  });
}

// ... (Rest of the main function and MyApp widget)
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Initialize notifications
  const android = AndroidInitializationSettings('@mipmap/ic_launcher');
  const iOS = DarwinInitializationSettings();
  const settings = InitializationSettings(android: android, iOS: iOS);
  await notificationsPlugin.initialize(settings);

  // iOS 10+ request permission
  if (Platform.isIOS) {
    await notificationsPlugin
        .resolvePlatformSpecificImplementation<
          IOSFlutterLocalNotificationsPlugin
        >()
        ?.requestPermissions(alert: true, badge: true, sound: true);
  }

  // Register Workmanager callbacks
  await Workmanager().initialize(callbackDispatcher);

  print("✅ Workmanager initialized");

  runApp(const MyApp());
}

// ---------- App ----------
class MyApp extends StatelessWidget {
  const MyApp({super.key});
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(useMaterial3: true, colorSchemeSeed: Colors.indigo),
      home: const MediaUploadScreen(),
    );
  }
}

// ---------- UploadScreen ----------
class MediaUploadScreen extends StatefulWidget {
  const MediaUploadScreen({super.key});

  @override
  _MediaUploadScreenState createState() => _MediaUploadScreenState();
}

class _MediaUploadScreenState extends State<MediaUploadScreen> {
  final ImagePicker _picker = ImagePicker();
  String? _uploadStatus;

  Future<void> _pickVideoFromGallery() async {
    final pickedFile = await _picker.pickVideo(source: ImageSource.gallery);
    if (pickedFile == null) return;

    final tempDir = await getTemporaryDirectory();
    final fileName = p.basename(pickedFile.path);
    final copiedFile = await File(
      pickedFile.path,
    ).copy('${tempDir.path}/$fileName');

    setState(() {
      _uploadStatus = null;
    });
    _scheduleUpload(copiedFile);

    print("file: ${copiedFile.path}");
    if (mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Video ready for upload')));
    }
  }

  void _scheduleUpload(File selectedMedia) {
    setState(() {
      _uploadStatus = 'Scheduling upload...';
    });

    Workmanager().registerOneOffTask(
      'uploadMediaTask',
      'uploadMediaTask',
      inputData: <String, dynamic>{
        'filePath': selectedMedia.path,
        'uploadUrl':
            'https://httpbin.org/post', // Replace with your actual upload URL
      },
      constraints: Constraints(networkType: NetworkType.connected),
    );

    setState(() {
      _uploadStatus = 'Upload scheduled. It will continue in the background.';
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Media Uploader')),
      body: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            ElevatedButton(
              onPressed: _pickVideoFromGallery,
              child: const Text('Pick and Upload Video'),
            ),
            const SizedBox(height: 20),
            if (_uploadStatus != null)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 20.0),
                child: Text(
                  _uploadStatus!,
                  style: TextStyle(
                    color: _uploadStatus!.contains('failed')
                        ? Colors.red
                        : Colors.green,
                    fontWeight: FontWeight.bold,
                  ),
                  textAlign: TextAlign.center,
                ),
              ),
          ],
        ),
      ),
    );
  }
}
