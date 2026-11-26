import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../bloc/game_bloc.dart';
import '../bloc/game_codec.dart';
import 'emote.dart';
import 'room.dart';
import 'room_repository.dart';

class OnlineGameSession {
  OnlineGameSession({
    required this.client,
    required this.room,
    required String userId,
    int matchMinutes = 0,
  }) : mySeat = room.seatOf(userId)!,
       isHost = room.hostId == userId {
    bloc = GameBloc(
      localSeat: mySeat,
      humanSeats: room.humanSeats,
      remote: !isHost,
      turnSeconds: room.turnSeconds,
      matchMinutes: matchMinutes,
      initialMatchEndsAt: room.gameEndsAt,
      targetScore: room.targetScore,
      botsEnabled: false,
      names: room.names,
    );
  }

  final SupabaseClient client;
  final Room room;
  final int mySeat;
  final bool isHost;
  late final GameBloc bloc;

  final ValueNotifier<bool> hostLost = ValueNotifier(false);
  final StreamController<Emote> _emotes = StreamController.broadcast();
  Stream<Emote> get emotes => _emotes.stream;

  final Map<int, RealtimeChannel> _downstream = {};
  final List<RealtimeChannel> _channels = [];
  final Map<int, DateTime> _lastEmote = {};
  RealtimeChannel? _myUpstream;
  StreamSubscription<Room?>? _roomSubscription;
  Timer? _heartbeat;
  DateTime _lastStateAt = DateTime.now();
  bool _disposed = false;

  Future<void> start() async {
    final peers = room.humanSeats.where((seat) => seat != mySeat);
    if (isHost) {
      await Future.wait([for (final seat in peers) _connectHostChannels(seat)]);
      if (_disposed) return;
      bloc.publishState = _publish;
      _roomSubscription = RoomRepository(client).watch(room.code).listen((
        updated,
      ) {
        final deadline = updated?.gameEndsAt;
        if (deadline != null && !bloc.isClosed) {
          bloc.add(MatchDeadlineSynced(deadline));
        }
      }, onError: (Object _) {});
      bloc.add(const GameStarted());
      _heartbeat = Timer.periodic(const Duration(seconds: 4), (_) {
        _publish(bloc.state);
      });
    } else {
      await _connectPlayerChannels();
      if (_disposed) return;
      requestResync();
      _heartbeat = Timer.periodic(const Duration(seconds: 3), (_) {
        if (bloc.state.phase != GamePhase.gameOver &&
            DateTime.now().difference(_lastStateAt) >
                const Duration(seconds: 15)) {
          hostLost.value = true;
        }
      });
    }
  }

  RealtimeChannel _channel(int seat, String direction) {
    final userId = room.seats[seat]!.userId!;
    final channel = client.channel(
      'kout-game:${room.code}:$userId:$direction',
      opts: const RealtimeChannelConfig(private: true, self: false),
    );
    _channels.add(channel);
    return channel;
  }

  Future<void> _subscribe(RealtimeChannel channel) {
    final joined = Completer<void>();
    channel.subscribe((status, error) {
      if (joined.isCompleted) return;
      if (status == RealtimeSubscribeStatus.subscribed) {
        joined.complete();
      } else if (status == RealtimeSubscribeStatus.channelError ||
          status == RealtimeSubscribeStatus.timedOut ||
          status == RealtimeSubscribeStatus.closed) {
        joined.completeError(StateError('Realtime connection failed'));
      }
    });
    return joined.future.timeout(const Duration(seconds: 12));
  }

  Future<void> _connectHostChannels(int seat) async {
    final down = _channel(seat, 'down');
    _downstream[seat] = down;
    final up = _channel(seat, 'up')
      ..onBroadcast(event: 'sync', callback: (_) => _publish(bloc.state))
      ..onBroadcast(
        event: 'action',
        callback: (payload) {
          if (_disposed || bloc.isClosed) return;
          try {
            final event = GameCodec.actionFromJson({...payload, 'seat': seat});
            if (event is BidPlaced ||
                event is TrumpChosen ||
                event is CardPlayed ||
                event is NextRoundRequested) {
              bloc.add(event!);
            } else if (event is SeatLeft) {
              bloc.add(event);
              _relayEmote(seat, 'غادر ${room.names[seat]}');
            }
          } catch (_) {
            // Ignore invalid game messages.
          }
        },
      )
      ..onBroadcast(
        event: 'emote',
        callback: (payload) {
          final text = payload['text'];
          if (text is String &&
              kQuickPhrases.contains(text) &&
              _acceptEmote(seat)) {
            _relayEmote(seat, text);
          }
        },
      );
    await Future.wait([_subscribe(down), _subscribe(up)]);
  }

  Future<void> _connectPlayerChannels() async {
    final down = _channel(mySeat, 'down')
      ..onBroadcast(
        event: 'state',
        callback: (payload) {
          if (_disposed || bloc.isClosed || payload['seat'] != mySeat) return;
          try {
            final state = GameCodec.decode(payload);
            _lastStateAt = DateTime.now();
            hostLost.value = false;
            bloc.add(StateReceived(state));
          } catch (_) {
            // A new heartbeat will replace a malformed or outdated snapshot.
          }
        },
      )
      ..onBroadcast(
        event: 'emote',
        callback: (payload) {
          final seat = payload['seat'];
          final text = payload['text'];
          if (!_disposed &&
              seat is int &&
              seat >= 0 &&
              seat < 4 &&
              text is String) {
            _emotes.add(Emote(seat: seat, text: text));
          }
        },
      );
    final up = _channel(mySeat, 'up');
    _myUpstream = up;
    bloc.sendAction = (event) {
      if (event is BidPlaced ||
          event is TrumpChosen ||
          event is CardPlayed ||
          event is NextRoundRequested) {
        up.sendBroadcastMessage(
          event: 'action',
          payload: GameCodec.actionToJson(event, mySeat),
        );
      }
    };
    await Future.wait([_subscribe(down), _subscribe(up)]);
  }

  void requestResync() {
    if (_disposed) return;
    if (isHost) {
      _publish(bloc.state);
    } else {
      _myUpstream?.sendBroadcastMessage(event: 'sync', payload: const {});
    }
  }

  void sendEmote(String text) {
    if (_disposed || !kQuickPhrases.contains(text) || !_acceptEmote(mySeat)) {
      return;
    }
    if (isHost) {
      _relayEmote(mySeat, text);
    } else {
      _emotes.add(Emote(seat: mySeat, text: text));
      _myUpstream?.sendBroadcastMessage(
        event: 'emote',
        payload: {'text': text},
      );
    }
  }

  bool _acceptEmote(int seat) {
    final now = DateTime.now();
    final last = _lastEmote[seat];
    if (last != null && now.difference(last) < const Duration(seconds: 1)) {
      return false;
    }
    _lastEmote[seat] = now;
    return true;
  }

  void _relayEmote(int seat, String text) {
    if (_disposed) return;
    _emotes.add(Emote(seat: seat, text: text));
    for (final entry in _downstream.entries) {
      if (entry.key == seat) continue;
      entry.value.sendBroadcastMessage(
        event: 'emote',
        payload: {'seat': seat, 'text': text},
      );
    }
  }

  void _publish(GameState state) {
    if (_disposed || state.phase == GamePhase.idle) return;
    for (final entry in _downstream.entries) {
      entry.value.sendBroadcastMessage(
        event: 'state',
        payload: GameCodec.encode(state, forSeat: entry.key),
      );
    }
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _heartbeat?.cancel();
    await _roomSubscription?.cancel();
    final upstream = _myUpstream;
    if (upstream != null) {
      try {
        await upstream
            .sendBroadcastMessage(
              event: 'action',
              payload: GameCodec.actionToJson(SeatLeft(mySeat), mySeat),
            )
            .timeout(const Duration(seconds: 2));
      } catch (_) {
        // A disconnected player can still leave from the database.
      }
    }
    await Future.wait(_channels.map(client.removeChannel));
    await _emotes.close();
    hostLost.dispose();
  }
}
