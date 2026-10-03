import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'audio_playback_service.dart';

class LocalPlaylist {
  final String id;
  final String name;
  final List<MusicTrack> tracks;

  const LocalPlaylist({
    required this.id,
    required this.name,
    this.tracks = const [],
  });

  LocalPlaylist copyWith({String? name, List<MusicTrack>? tracks}) =>
      LocalPlaylist(
        id: id,
        name: name ?? this.name,
        tracks: tracks ?? this.tracks,
      );
}

class LocalPlaylistService {
  static const _storageKey = 'local_music_playlists_v1';

  Future<List<LocalPlaylist>> load() async {
    final preferences = await SharedPreferences.getInstance();
    final encoded = preferences.getString(_storageKey);
    if (encoded == null || encoded.isEmpty) return const [];

    try {
      final data = jsonDecode(encoded) as List<dynamic>;
      return data.map((playlist) {
        final map = playlist as Map<String, dynamic>;
        final tracks = (map['tracks'] as List<dynamic>? ?? const []).map((
          item,
        ) {
          final track = item as Map<String, dynamic>;
          return MusicTrack(
            messageId: (track['id'] as num).toInt(),
            conversationId: 0,
            url: track['url'] as String,
            title: track['title'] as String,
            duration: (track['duration'] as num?)?.toInt() ?? 0,
            createdAt: DateTime.fromMillisecondsSinceEpoch(
              (track['addedAt'] as num?)?.toInt() ?? 0,
            ),
            senderName: track['artist'] as String?,
          );
        }).toList();
        return LocalPlaylist(
          id: map['id'] as String,
          name: map['name'] as String,
          tracks: tracks,
        );
      }).toList();
    } catch (_) {
      return const [];
    }
  }

  Future<void> save(List<LocalPlaylist> playlists) async {
    final preferences = await SharedPreferences.getInstance();
    final data = playlists
        .map(
          (playlist) => {
            'id': playlist.id,
            'name': playlist.name,
            'tracks': playlist.tracks
                .map(
                  (track) => {
                    'id': track.messageId,
                    'url': track.url,
                    'title': track.title,
                    'duration': track.duration,
                    'addedAt': track.createdAt.millisecondsSinceEpoch,
                    'artist': track.senderName,
                  },
                )
                .toList(),
          },
        )
        .toList();
    await preferences.setString(_storageKey, jsonEncode(data));
  }
}
