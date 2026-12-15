import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

/// Host of a local Firebase Emulator Suite, set only for testing with
/// `--dart-define=SSD_EMULATOR_HOST=10.0.2.2` (Android emulator → this PC).
/// Empty in every normal build, so release apps always use the live project.
const String emulatorHost = String.fromEnvironment('SSD_EMULATOR_HOST');

/// Points Firestore and Auth at the local emulators when [emulatorHost] is
/// set, so tests never read or write the live database. Call right after
/// `Firebase.initializeApp`, before any other Firebase use. Ports match
/// `firebase/firebase.json`.
Future<void> useEmulatorIfRequested() async {
  if (emulatorHost.isEmpty) return;
  FirebaseFirestore.instance.useFirestoreEmulator(emulatorHost, 8080);
  await FirebaseAuth.instance.useAuthEmulator(emulatorHost, 9099);
}
