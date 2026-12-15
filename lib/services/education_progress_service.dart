import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

class EducationProgressService {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final FirebaseAuth _auth = FirebaseAuth.instance;

  CollectionReference<Map<String, dynamic>>? get _progress {
    final user = _auth.currentUser;
    if (user == null) return null;
    return _firestore
        .collection('users')
        .doc(user.uid)
        .collection('education_progress');
  }

  String _id(String title) => Uri.encodeComponent(title);

  Stream<Map<String, Map<String, dynamic>>> watchProgress() {
    final collection = _progress;
    if (collection == null) return Stream.value({});
    return collection.snapshots().map((snapshot) {
      return {
        for (final doc in snapshot.docs) doc.data()['title']?.toString() ?? doc.id:
            doc.data(),
      };
    });
  }

  Future<Map<String, dynamic>?> get(String title) async {
    final collection = _progress;
    if (collection == null) return null;
    final snapshot = await collection.doc(_id(title)).get();
    return snapshot.exists ? snapshot.data() : null;
  }

  Future<void> markRead(String title) async {
    final collection = _progress;
    if (collection == null) return;
    await collection.doc(_id(title)).set({
      'title': title,
      'isRead': true,
      'readAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  Future<void> setFavorite(String title, bool value) async {
    final collection = _progress;
    if (collection == null) return;
    await collection.doc(_id(title)).set({
      'title': title,
      'isFavorite': value,
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }
}
