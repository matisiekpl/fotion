import 'decoding.dart';
import 'encoding.dart';

class ID {
  int client;
  int clock;

  ID(this.client, this.clock);

  static bool compare(ID? first, ID? second) =>
      identical(first, second) ||
      (first != null && second != null && first.client == second.client && first.clock == second.clock);

  void write(Encoder encoder) {
    encoder.writeVarUint(client);
    encoder.writeVarUint(clock);
  }

  static ID read(Decoder decoder) => ID(decoder.readVarUint(), decoder.readVarUint());

  Map<String, Object?> toJson() => {'client': client, 'clock': clock};

  @override
  String toString() => 'ID($client, $clock)';
}
