import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';
import 'package:on_audio_query/on_audio_query.dart';
import 'package:permission_handler/permission_handler.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const MyMusicApp());
}

class MyMusicApp extends StatelessWidget {
  const MyMusicApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'MyMusic',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark(useMaterial3: true).copyWith(
        scaffoldBackgroundColor: const Color(0xFF000000),
        colorScheme: const ColorScheme.dark(
          primary: Color(0xFF3390EC),
          surface: Color(0xFF101218),
        ),
      ),
      home: const MusicHomePage(),
    );
  }
}

class MusicHomePage extends StatefulWidget {
  const MusicHomePage({super.key});

  @override
  State<MusicHomePage> createState() => _MusicHomePageState();
}

class _MusicHomePageState extends State<MusicHomePage> {
  final OnAudioQuery _audioQuery = OnAudioQuery();
  final AudioPlayer _player = AudioPlayer();

  List<SongModel> _allSongs = [];
  List<SongModel> _filteredSongs = [];
  Map<String, List<SongModel>> _folders = {};

  SongModel? _currentSong;
  bool _isLoading = true;
  bool _hasPermission = false;
  int _selectedTab = 0; // 0: Qo'shiqlar, 1: Papkalar, 2: Qidiruv
  String _searchQuery = '';
  String? _selectedFolder;

  @override
  void initState() {
    super.initState();
    _initPermissionsAndScan();
    _player.playerStateStream.listen((state) {
      if (state.processingState == ProcessingState.completed) {
        _playNext();
      }
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _player.dispose();
    super.dispose();
  }

  Future<void> _initPermissionsAndScan() async {
    setState(() => _isLoading = true);

    // Android 13+ uchun Permission.audio, eski versiyalar (A30s) uchun Permission.storage
    bool granted = false;
    if (await Permission.audio.request().isGranted) {
      granted = true;
    } else if (await Permission.storage.request().isGranted) {
      granted = true;
    } else {
      granted = await _audioQuery.checkAndRequest(retryRequest: false);
    }

    if (!granted) {
      setState(() {
        _hasPermission = false;
        _isLoading = false;
      });
      return;
    }

    final rawSongs = await _audioQuery.querySongs(
      sortType: SongSortType.DATE_ADDED,
      orderType: OrderType.DESC_OR_GREATER,
      uriType: UriType.EXTERNAL,
      ignoreCase: true,
    );

    // 15 soniyadan qisqa audio xabar/ringtonlarni filtrlaymiz
    final validSongs = rawSongs.where((s) {
      final dur = s.duration ?? 0;
      return dur > 15000;
    }).toList();

    final Map<String, List<SongModel>> folderMap = {};
    for (final song in validSongs) {
      final path = song.data;
      final parts = path.split('/');
      final folderName = parts.length >= 2 ? parts[parts.length - 2] : 'Asosiy';
      folderMap.putIfAbsent(folderName, () => []).add(song);
    }

    setState(() {
      _hasPermission = true;
      _allSongs = validSongs;
      _filteredSongs = validSongs;
      _folders = folderMap;
      _isLoading = false;
    });
  }

  Future<void> _playSong(SongModel song) async {
    try {
      setState(() => _currentSong = song);
      await _player.setAudioSource(AudioSource.uri(Uri.parse(song.uri!)));
      await _player.play();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Musiqani ochib bo‘lmadi: $e')),
        );
      }
    }
  }

  void _playNext() {
    if (_filteredSongs.isEmpty || _currentSong == null) return;
    final idx = _filteredSongs.indexWhere((s) => s.id == _currentSong!.id);
    final nextIdx = (idx + 1) % _filteredSongs.length;
    _playSong(_filteredSongs[nextIdx]);
  }

  void _playPrev() {
    if (_filteredSongs.isEmpty || _currentSong == null) return;
    final idx = _filteredSongs.indexWhere((s) => s.id == _currentSong!.id);
    final prevIdx = (idx - 1 + _filteredSongs.length) % _filteredSongs.length;
    _playSong(_filteredSongs[prevIdx]);
  }

  void _applySearch(String query) {
    setState(() {
      _searchQuery = query;
      if (query.trim().isEmpty) {
        _filteredSongs = _allSongs;
      } else {
        final q = query.toLowerCase();
        _filteredSongs = _allSongs.where((s) {
          return s.title.toLowerCase().contains(q) ||
              (s.artist ?? '').toLowerCase().contains(q);
        }).toList();
      }
    });
  }

  String _formatDuration(int ms) {
    final totalSec = ms ~/ 1000;
    final min = totalSec ~/ 60;
    final sec = totalSec % 60;
    return '$min:${sec.toString().padLeft(2, '0')}';
  }

  void _openFullPlayer() {
    if (_currentSong == null) return;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _FullPlayerSheet(
        song: _currentSong!,
        player: _player,
        onNext: _playNext,
        onPrev: _playPrev,
        formatDuration: _formatDuration,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      extendBody: true,
      body: Stack(
        children: [
          // Fondagi yengil Liquid Glass nur
          Positioned(
            top: -120,
            left: -80,
            child: Container(
              width: 300,
              height: 300,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: const Color(0xFF3390EC).withOpacity(0.16),
              ),
            ),
          ),
          SafeArea(
            bottom: false,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildHeader(),
                if (_selectedTab == 2) _buildSearchBar(),
                Expanded(child: _buildBody()),
              ],
            ),
          ),
          // Suzuvchi Mini-pleyer
          if (_currentSong != null)
            Positioned(
              left: 14,
              right: 14,
              bottom: 86,
              child: _buildMiniPlayer(),
            ),
          // Suzuvchi Liquid Glass Navigation Capsule
          Positioned(
            left: 24,
            right: 24,
            bottom: 18,
            child: _buildBottomNav(),
          ),
        ],
      ),
    );
  }

  Widget _buildHeader() {
    String title = "Qo'shiqlar";
    if (_selectedTab == 1) title = _selectedFolder ?? "Papkalar";
    if (_selectedTab == 2) title = "Qidiruv";

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 16, 10),
      child: Row(
        children: [
          if (_selectedTab == 1 && _selectedFolder != null)
            IconButton(
              icon: const Icon(Icons.arrow_back_ios_new, size: 20),
              onPressed: () => setState(() => _selectedFolder = null),
            ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 28,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.5,
                  ),
                ),
                Text(
                  '${_allSongs.length} ta musiqa topildi',
                  style: TextStyle(fontSize: 13, color: Colors.grey[400]),
                ),
              ],
            ),
          ),
          IconButton(
            onPressed: _initPermissionsAndScan,
            icon: const Icon(Icons.refresh_rounded, color: Color(0xFF3390EC)),
            tooltip: 'Qayta skanerlash',
          ),
        ],
      ),
    );
  }

  Widget _buildSearchBar() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(18),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
          child: Container(
            color: Colors.white.withOpacity(0.08),
            child: TextField(
              onChanged: _applySearch,
              style: const TextStyle(color: Colors.white),
              decoration: InputDecoration(
                hintText: 'Qo‘shiq yoki ijrochi qidirish...',
                hintStyle: TextStyle(color: Colors.grey[400]),
                prefixIcon: const Icon(Icons.search, color: Colors.grey),
                border: InputBorder.none,
                contentPadding: const EdgeInsets.symmetric(vertical: 14),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildBody() {
    if (_isLoading) {
      return const Center(
        child: CircularProgressIndicator(color: Color(0xFF3390EC)),
      );
    }

    if (!_hasPermission) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.folder_off, size: 56, color: Colors.grey),
              const SizedBox(height: 12),
              const Text(
                'Musiqalarni ko‘rish uchun xotiraga ruxsat bering',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 16),
              ),
              const SizedBox(height: 16),
              ElevatedButton(
                onPressed: _initPermissionsAndScan,
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF3390EC),
                  foregroundColor: Colors.white,
                ),
                child: const Text('Ruxsat berish'),
              ),
            ],
          ),
        ),
      );
    }

    if (_selectedTab == 1 && _selectedFolder == null) {
      final folderKeys = _folders.keys.toList()..sort();
      return ListView.builder(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 170),
        itemCount: folderKeys.length,
        itemBuilder: (_, idx) {
          final name = folderKeys[idx];
          final count = _folders[name]!.length;
          return ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            leading: Container(
              width: 46,
              height: 46,
              decoration: BoxDecoration(
                color: const Color(0xFF3390EC).withOpacity(0.18),
                borderRadius: BorderRadius.circular(14),
              ),
              child: const Icon(Icons.folder_rounded, color: Color(0xFF3390EC)),
            ),
            title: Text(name, style: const TextStyle(fontWeight: FontWeight.w600)),
            subtitle: Text('$count ta trek', style: TextStyle(color: Colors.grey[400])),
            trailing: const Icon(Icons.chevron_right, color: Colors.grey),
            onTap: () => setState(() => _selectedFolder = name),
          );
        },
      );
    }

    final list = (_selectedTab == 1 && _selectedFolder != null)
        ? (_folders[_selectedFolder!] ?? [])
        : _filteredSongs;

    if (list.isEmpty) {
      return Center(
        child: Text(
          _searchQuery.isNotEmpty ? 'Hech narsa topilmadi' : 'Musiqa fayllari topilmadi',
          style: TextStyle(color: Colors.grey[400]),
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(14, 4, 14, 170),
      itemCount: list.length,
      itemBuilder: (_, idx) {
        final song = list[idx];
        final isPlayingThis = _currentSong?.id == song.id;
        return Container(
          margin: const EdgeInsets.only(bottom: 6),
          decoration: BoxDecoration(
            color: isPlayingThis
                ? const Color(0xFF3390EC).withOpacity(0.16)
                : Colors.white.withOpacity(0.03),
            borderRadius: BorderRadius.circular(16),
          ),
          child: ListTile(
            onTap: () => _playSong(song),
            leading: QueryArtworkWidget(
              id: song.id,
              type: ArtworkType.AUDIO,
              artworkBorder: BorderRadius.circular(12),
              nullArtworkWidget: Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: isPlayingThis
                      ? const Color(0xFF3390EC)
                      : Colors.white.withOpacity(0.08),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(Icons.music_note_rounded, color: Colors.white),
              ),
            ),
            title: Text(
              song.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontWeight: FontWeight.w600,
                color: isPlayingThis ? const Color(0xFF56A8FF) : Colors.white,
              ),
            ),
            subtitle: Text(
              song.artist == '<unknown>' ? 'Noma‘lum ijrochi' : (song.artist ?? ''),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: Colors.grey[400], fontSize: 12),
            ),
            trailing: Text(
              _formatDuration(song.duration ?? 0),
              style: TextStyle(color: Colors.grey[400], fontSize: 12),
            ),
          ),
        );
      },
    );
  }

  Widget _buildMiniPlayer() {
    final song = _currentSong!;
    return GestureDetector(
      onTap: _openFullPlayer,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(22),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: const Color(0xFF141820).withOpacity(0.82),
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: Colors.white.withOpacity(0.12)),
            ),
            child: Row(
              children: [
                QueryArtworkWidget(
                  id: song.id,
                  type: ArtworkType.AUDIO,
                  artworkWidth: 42,
                  artworkHeight: 42,
                  artworkBorder: BorderRadius.circular(10),
                  nullArtworkWidget: Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      color: const Color(0xFF3390EC),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(Icons.music_note, color: Colors.white, size: 22),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        song.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
                      ),
                      Text(
                        song.artist == '<unknown>' ? 'Noma‘lum ijrochi' : (song.artist ?? ''),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: Colors.grey[400], fontSize: 12),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  icon: Icon(
                    _player.playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                    size: 28,
                    color: Colors.white,
                  ),
                  onPressed: () {
                    if (_player.playing) {
                      _player.pause();
                    } else {
                      _player.play();
                    }
                  },
                ),
                IconButton(
                  icon: const Icon(Icons.skip_next_rounded, size: 26, color: Colors.white),
                  onPressed: _playNext,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildBottomNav() {
    return ClipRRect(
      borderRadius: BorderRadius.circular(30),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 22, sigmaY: 22),
        child: Container(
          height: 58,
          decoration: BoxDecoration(
            color: const Color(0xFF141820).withOpacity(0.78),
            borderRadius: BorderRadius.circular(30),
            border: Border.all(color: Colors.white.withOpacity(0.12)),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              _navItem(0, Icons.music_note_rounded, 'Qo‘shiqlar'),
              _navItem(1, Icons.folder_rounded, 'Papkalar'),
              _navItem(2, Icons.search_rounded, 'Qidiruv'),
            ],
          ),
        ),
      ),
    );
  }

  Widget _navItem(int index, IconData icon, String label) {
    final active = _selectedTab == index;
    return GestureDetector(
      onTap: () => setState(() {
        _selectedTab = index;
        if (index != 1) _selectedFolder = null;
      }),
      behavior: HitTestBehavior.opaque,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
        decoration: BoxDecoration(
          color: active ? const Color(0xFF3390EC).withOpacity(0.22) : Colors.transparent,
          borderRadius: BorderRadius.circular(22),
        ),
        child: Row(
          children: [
            Icon(icon, size: 22, color: active ? const Color(0xFF56A8FF) : Colors.grey[400]),
            if (active) ...[
              const SizedBox(width: 6),
              Text(
                label,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFF56A8FF),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _FullPlayerSheet extends StatelessWidget {
  final SongModel song;
  final AudioPlayer player;
  final VoidCallback onNext;
  final VoidCallback onPrev;
  final String Function(int) formatDuration;

  const _FullPlayerSheet({
    required this.song,
    required this.player,
    required this.onNext,
    required this.onPrev,
    required this.formatDuration,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      height: MediaQuery.of(context).size.height * 0.88,
      decoration: const BoxDecoration(
        color: Color(0xFF0A0D12),
        borderRadius: BorderRadius.vertical(top: Radius.circular(30)),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
      child: Column(
        children: [
          Container(
            width: 42,
            height: 4,
            decoration: BoxDecoration(
              color: Colors.grey[700],
              borderRadius: BorderRadius.circular(4),
            ),
          ),
          const Spacer(),
          QueryArtworkWidget(
            id: song.id,
            type: ArtworkType.AUDIO,
            artworkWidth: 260,
            artworkHeight: 260,
            artworkBorder: BorderRadius.circular(24),
            nullArtworkWidget: Container(
              width: 260,
              height: 260,
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [Color(0xFF3390EC), Color(0xFF1A2540)],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.circular(24),
              ),
              child: const Icon(Icons.music_note_rounded, size: 96, color: Colors.white),
            ),
          ),
          const SizedBox(height: 32),
          Text(
            song.title,
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 6),
          Text(
            song.artist == '<unknown>' ? 'Noma‘lum ijrochi' : (song.artist ?? ''),
            style: TextStyle(fontSize: 15, color: Colors.grey[400]),
          ),
          const SizedBox(height: 24),
          StreamBuilder<Duration>(
            stream: player.positionStream,
            builder: (_, snapshot) {
              final pos = snapshot.data ?? Duration.zero;
              final dur = player.duration ?? Duration(milliseconds: song.duration ?? 1);
              final maxMs = dur.inMilliseconds > 0 ? dur.inMilliseconds.toDouble() : 1.0;
              final valMs = pos.inMilliseconds.toDouble().clamp(0.0, maxMs);
              return Column(
                children: [
                  Slider(
                    value: valMs,
                    max: maxMs,
                    activeColor: const Color(0xFF3390EC),
                    inactiveColor: Colors.white24,
                    onChanged: (v) => player.seek(Duration(milliseconds: v.toInt())),
                  ),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(formatDuration(pos.inMilliseconds),
                          style: TextStyle(color: Colors.grey[400], fontSize: 12)),
                      Text(formatDuration(dur.inMilliseconds),
                          style: TextStyle(color: Colors.grey[400], fontSize: 12)),
                    ],
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: 16),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              IconButton(
                iconSize: 40,
                icon: const Icon(Icons.skip_previous_rounded),
                onPressed: onPrev,
              ),
              const SizedBox(width: 24),
              StreamBuilder<PlayerState>(
                stream: player.playerStateStream,
                builder: (_, snap) {
                  final playing = snap.data?.playing ?? false;
                  return Container(
                    width: 68,
                    height: 68,
                    decoration: const BoxDecoration(
                      color: Color(0xFF3390EC),
                      shape: BoxShape.circle,
                    ),
                    child: IconButton(
                      iconSize: 38,
                      color: Colors.white,
                      icon: Icon(playing ? Icons.pause_rounded : Icons.play_arrow_rounded),
                      onPressed: () => playing ? player.pause() : player.play(),
                    ),
                  );
                },
              ),
              const SizedBox(width: 24),
              IconButton(
                iconSize: 40,
                icon: const Icon(Icons.skip_next_rounded),
                onPressed: onNext,
              ),
            ],
          ),
          const Spacer(),
        ],
      ),
    );
  }
}
