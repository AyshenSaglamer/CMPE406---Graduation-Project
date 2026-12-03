import 'package:flutter/material.dart';

import '../navigation/session_navigation.dart';

/// Doctors use the web panel, not the mobile app. Their accounts are created by
/// an admin (there is no "Doctor" option on the first screen), so a doctor only
/// lands here by signing in with that account on a phone, or by a saved
/// session from an older version of the app.
class DoctorWebOnlyScreen extends StatelessWidget {
  const DoctorWebOnlyScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF7FAFD),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 80,
                  height: 80,
                  decoration: BoxDecoration(
                    color: const Color(0xFFEAF5FF),
                    borderRadius: BorderRadius.circular(24),
                  ),
                  child: const Icon(
                    Icons.desktop_windows_rounded,
                    color: Color(0xFF168AF7),
                    size: 38,
                  ),
                ),
                const SizedBox(height: 22),
                const Text(
                  'Doctors use the web panel',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF1A202C),
                  ),
                ),
                const SizedBox(height: 10),
                const Text(
                  'Your patients, their glucose readings and reports are on '
                  'the DiaMate web panel. Please sign in there from a computer.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 14,
                    height: 1.4,
                    color: Color(0xFF718096),
                  ),
                ),
                const SizedBox(height: 28),
                SizedBox(
                  width: double.infinity,
                  height: 50,
                  child: ElevatedButton.icon(
                    onPressed: () => logoutAndReturnToStart(context),
                    icon: const Icon(Icons.logout_rounded),
                    label: const Text('Sign out'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF168AF7),
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
