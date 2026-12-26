import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:http/http.dart' as http;
import 'package:phamijam/models/track.dart';
import 'package:phamijam/services/audio_duration_probe.dart';
import 'package:phamijam/services/drive_duration_cache_service.dart';
import 'package:phamijam/services/drive_folder_service.dart';
import 'package:phamijam/services/drive_song_names.dart';
import 'package:phamijam/services/google_drive_auth_service.dart';
import 'package:phamijam/services/log_service.dart';

const String phamiJamFolderName = 'PhamiJam';

const String _logTag = 'GoogleDriveService';
const String _driveApiBase = 'https://www.googleapis.com/drive/v3';
const String driveTrackIdPrefix = 'drive:';

class GoogleDriveApiException implements Exception {
  final String message;
  GoogleDriveApiException(this.message);

  @override
  String toString() => message;
}

class GoogleDriveService {
  GoogleDriveService._();

  static String get _apiKey => dotenv.env['DRIVE_API_KEY'] ?? '';

  static Future<Map<String, String>> _authHeaders() async {
    final requiresAuth = await DriveFolderService.getRequiresAuth();
    if (!requiresAuth) return const {};
    final token = await GoogleDriveAuthService.ensureAccessToken();
    if (token == null || token.isEmpty) return const {};
    return {'Authorization': 'Bearer $token'};
  }

  static Future<List<Track>?> listAudioFiles() async {
    final folderId = await DriveFolderService.getFolderId();
    if (folderId == null) return null;

    final headers = await _authHeaders();
    final uri = Uri.parse('$_driveApiBase/files').replace(
      queryParameters: {
        'q':
            "'$folderId' in parents and trashed = false and mimeType contains 'audio/'",
        'fields': 'files(id,name,createdTime)',
        'pageSize': '200',
        'key': _apiKey,
      },
    );

    final response = await http.get(uri, headers: headers);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      debugPrint(
        '$_logTag: list files failed (${response.statusCode}): ${response.body}',
      );
      throw GoogleDriveApiException(
        'Failed to list Google Drive folder (${response.statusCode}).',
      );
    }

    final payload = jsonDecode(response.body) as Map<String, dynamic>;
    final files = (payload['files'] as List? ?? const [])
        .whereType<Map<String, dynamic>>();

    final names = DriveSongNames.instance;
    await names.load();
    names.rememberFiles({
      for (final file in files)
        if (file case {'id': final String id, 'name': final String name})
          id: _stripExtension(name),
    });

    return Future.wait(files.map(_trackFromFile));
  }

  static Future<String> findOrCreatePhamiJamFolder(String accessToken) async {
    final headers = {'Authorization': 'Bearer $accessToken'};

    final listUri = Uri.parse('$_driveApiBase/files').replace(
      queryParameters: {
        'q':
            "name = '$phamiJamFolderName' and mimeType = 'application/vnd.google-apps.folder' and trashed = false",
        'fields': 'files(id,name)',
        'pageSize': '1',
      },
    );
    final listResponse = await http.get(listUri, headers: headers);
    if (listResponse.statusCode < 200 || listResponse.statusCode >= 300) {
      debugPrint(
        '$_logTag: folder search failed (${listResponse.statusCode}): '
        '${listResponse.body}',
      );
      throw GoogleDriveApiException(
        'Failed to search Google Drive (${listResponse.statusCode}).',
      );
    }

    final listPayload = jsonDecode(listResponse.body) as Map<String, dynamic>;
    final existing = (listPayload['files'] as List? ?? const [])
        .whereType<Map<String, dynamic>>();
    if (existing.isNotEmpty) {
      final id = existing.first['id'] as String?;
      if (id != null && id.isNotEmpty) return id;
    }

    final createResponse = await http.post(
      Uri.parse('$_driveApiBase/files'),
      headers: {...headers, 'Content-Type': 'application/json'},
      body: jsonEncode({
        'name': phamiJamFolderName,
        'mimeType': 'application/vnd.google-apps.folder',
      }),
    );
    if (createResponse.statusCode < 200 || createResponse.statusCode >= 300) {
      debugPrint(
        '$_logTag: folder create failed (${createResponse.statusCode}): '
        '${createResponse.body}',
      );
      throw GoogleDriveApiException(
        'Failed to create the PhamiJam Drive folder '
        '(${createResponse.statusCode}).',
      );
    }

    final created = jsonDecode(createResponse.body) as Map<String, dynamic>;
    final id = created['id'] as String?;
    if (id == null || id.isEmpty) {
      throw GoogleDriveApiException('Drive did not return a folder id.');
    }
    return id;
  }

  static Future<Track> _trackFromFile(Map<String, dynamic> file) async {
    final id = file['id'] as String? ?? '';
    final name = file['name'] as String? ?? 'Unknown song';
    final createdTime = file['createdTime'] as String?;
    final parsed = DriveSongNames.instance.nameOf(
      id,
      fallbackName: _stripExtension(name),
    );
    final cachedDuration = await DriveDurationCacheService.getDuration(id);

    return Track(
      id: 'drive-$id',
      title: parsed.title,
      artist: parsed.artist,
      thumbnailUrl: '',
      duration: cachedDuration ?? Duration.zero,
      videoId: '$driveTrackIdPrefix$id',
      addedAt: createdTime != null ? DateTime.tryParse(createdTime) : null,
    );
  }

  static String _stripExtension(String fileName) {
    final dotIndex = fileName.lastIndexOf('.');
    if (dotIndex <= 0) return fileName;
    return fileName.substring(0, dotIndex);
  }

  static Future<bool> canAccessFolder(String folderId) async {
    final uri = Uri.parse(
      '$_driveApiBase/files/$folderId',
    ).replace(queryParameters: {'fields': 'id,mimeType', 'key': _apiKey});
    try {
      final response = await http.get(uri);
      if (response.statusCode < 200 || response.statusCode >= 300) {
        return false;
      }
      final payload = jsonDecode(response.body) as Map<String, dynamic>;
      return payload['mimeType'] == 'application/vnd.google-apps.folder';
    } catch (error) {
      Log.e('drive', 'can access folder failed', error);
      debugPrint('$_logTag: folder access check failed: $error');
      return false;
    }
  }

  static Future<Map<String, String>> streamHeaders(String fileId) =>
      _authHeaders();

  static Uri streamUri(String fileId) => Uri.parse(
    '$_driveApiBase/files/$fileId',
  ).replace(queryParameters: {'alt': 'media', 'key': _apiKey});

  static final Set<String> _probeTried = {};
  static bool _probeRefused = false;

  static Future<void> fillMissingDetails(
    List<String> fileIds,
    void Function(String fileId, Duration duration) onDuration,
  ) async {
    if (_probeRefused) return;
    if (!await DriveFolderService.getRequiresAuth()) return;
    final names = DriveSongNames.instance;
    await names.load();
    var failuresInARow = 0;
    for (final fileId in List.of(fileIds)) {
      if (_probeRefused) return;
      final knownDuration = await DriveDurationCacheService.getDuration(fileId);
      if (knownDuration != null && names.hasReadTags(fileId)) continue;
      if (!_probeTried.add(fileId)) continue;
      try {
        final details = await AudioDurationProbe.probe(
          streamUri(fileId),
          headers: await streamHeaders(fileId),
        );
        if (details == null) {
          failuresInARow++;
        } else {
          failuresInARow = 0;
          names.setTags(fileId, details.tags);
          final duration = details.duration;
          if (knownDuration == null && duration != null) {
            await DriveDurationCacheService.setDuration(fileId, duration);
            onDuration(fileId, duration);
          }
        }
      } on ProbeRefusedException catch (error) {
        _probeRefused = true;
        Log.w('drive', 'Drive refused a song lookup, stopping', error);
        return;
      } catch (error) {
        failuresInARow++;
        Log.w('drive', 'could not read the details of a Drive song', error);
      }
      if (failuresInARow >= 3) {
        Log.w('drive', 'stopping song lookups after repeated failures');
        return;
      }
      await Future<void>.delayed(
        Duration(milliseconds: knownDuration == null ? 400 : 1000),
      );
    }
  }
}
