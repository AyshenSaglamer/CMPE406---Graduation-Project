import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../data/meal_draft.dart';
import '../screens/food_camera_screen.dart';
import '../screens/meal_entry_screen.dart';

/// Older drafts are ignored: the user has moved on.
const _maxDraftAge = Duration(minutes: 15);

/// Called when the app starts. If Android closed it while the camera or
/// gallery was open for a meal, the meal form opens again as it was, and goes
/// on with the photo that was taken. Without a photo (the camera was
/// cancelled) only the form comes back.
Future<void> recoverMealPhoto(
  NavigatorState navigator, {
  required int userId,
  Future<PickedPhoto?> Function() lostPhoto = retrieveLostMealPhoto,
}) async {
  final draft = await MealDraftStorage.take();
  if (draft == null ||
      draft.userId != userId ||
      DateTime.now().difference(draft.savedAt) > _maxDraftAge) {
    return;
  }

  final photo = await lostPhoto();
  if (!navigator.mounted) {
    return;
  }

  navigator.push(
    MaterialPageRoute<void>(
      builder: (_) => MealEntryScreen(
        patientId: draft.patientId,
        patientName: draft.patientName,
        draft: draft,
        recoveredPhoto: photo,
      ),
    ),
  );
}

/// The photo Android kept for the app. The camera's answer can arrive a moment
/// after the app has started, so it is asked for a few times.
Future<PickedPhoto?> retrieveLostMealPhoto() async {
  for (var i = 0; i < 8; i++) {
    try {
      final lost = await ImagePicker().retrieveLostData();
      final file = lost.file;
      if (file != null) {
        return await toPickedPhoto(file);
      }
      if (lost.exception != null) {
        return null;
      }
    } catch (_) {
      // Not Android, or the file is gone: the form opens without a photo.
      return null;
    }
    await Future<void>.delayed(const Duration(milliseconds: 250));
  }
  return null;
}
