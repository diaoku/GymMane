import 'dart:typed_data';

/// Where one person's copy of the state and unsent photos are kept on this device.
abstract class PhoneStore {
  Future<Map<String, String>> readAll();

  /// Writes and drops in one step, all or nothing where the device allows it. Throws when it could not be kept.
  Future<void> write(Map<String, String> put, [Set<String> drop = const {}]);

  Future<List<String>> mediaNames();

  Future<Uint8List?> readMedia(String name);

  Future<void> putMedia(String name, Uint8List bytes);

  Future<void> dropMedia(String name);

  Future<void> clear();
}
