import 'dart:typed_data';

class Sha256 {
  static const List<int> roundConstants = [
    0x428a2f98,
    0x71374491,
    0xb5c0fbcf,
    0xe9b5dba5,
    0x3956c25b,
    0x59f111f1,
    0x923f82a4,
    0xab1c5ed5,
    0xd807aa98,
    0x12835b01,
    0x243185be,
    0x550c7dc3,
    0x72be5d74,
    0x80deb1fe,
    0x9bdc06a7,
    0xc19bf174,
    0xe49b69c1,
    0xefbe4786,
    0x0fc19dc6,
    0x240ca1cc,
    0x2de92c6f,
    0x4a7484aa,
    0x5cb0a9dc,
    0x76f988da,
    0x983e5152,
    0xa831c66d,
    0xb00327c8,
    0xbf597fc7,
    0xc6e00bf3,
    0xd5a79147,
    0x06ca6351,
    0x14292967,
    0x27b70a85,
    0x2e1b2138,
    0x4d2c6dfc,
    0x53380d13,
    0x650a7354,
    0x766a0abb,
    0x81c2c92e,
    0x92722c85,
    0xa2bfe8a1,
    0xa81a664b,
    0xc24b8b70,
    0xc76c51a3,
    0xd192e819,
    0xd6990624,
    0xf40e3585,
    0x106aa070,
    0x19a4c116,
    0x1e376c08,
    0x2748774c,
    0x34b0bcb5,
    0x391c0cb3,
    0x4ed8aa4a,
    0x5b9cca4f,
    0x682e6ff3,
    0x748f82ee,
    0x78a5636f,
    0x84c87814,
    0x8cc70208,
    0x90befffa,
    0xa4506ceb,
    0xbef9a3f7,
    0xc67178f2,
  ];

  static int rotateRight(int value, int count) => ((value >> count) | (value << (32 - count))) & 0xffffffff;

  static Uint8List digest(Uint8List data) {
    final paddedLength = ((data.length + 9 + 63) ~/ 64) * 64;
    final padded = Uint8List(paddedLength)..setAll(0, data);
    padded[data.length] = 0x80;
    final bitLength = data.length * 8;
    final view = ByteData.sublistView(padded);
    view.setUint32(paddedLength - 8, bitLength ~/ 0x100000000);
    view.setUint32(paddedLength - 4, bitLength & 0xffffffff);
    final hash = [0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a, 0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19];
    final words = List<int>.filled(64, 0);
    for (var chunk = 0; chunk < paddedLength; chunk += 64) {
      for (var index = 0; index < 16; index++) {
        words[index] = view.getUint32(chunk + index * 4);
      }
      for (var index = 16; index < 64; index++) {
        final first = words[index - 15];
        final second = words[index - 2];
        final sigmaZero = rotateRight(first, 7) ^ rotateRight(first, 18) ^ (first >> 3);
        final sigmaOne = rotateRight(second, 17) ^ rotateRight(second, 19) ^ (second >> 10);
        words[index] = (words[index - 16] + sigmaZero + words[index - 7] + sigmaOne) & 0xffffffff;
      }
      final state = List<int>.of(hash);
      for (var index = 0; index < 64; index++) {
        final fifth = state[4];
        final current = state[0];
        final sumOne = rotateRight(fifth, 6) ^ rotateRight(fifth, 11) ^ rotateRight(fifth, 25);
        final choice = (fifth & state[5]) ^ (~fifth & 0xffffffff & state[6]);
        final first = (state[7] + sumOne + choice + roundConstants[index] + words[index]) & 0xffffffff;
        final sumZero = rotateRight(current, 2) ^ rotateRight(current, 13) ^ rotateRight(current, 22);
        final majority = (current & state[1]) ^ (current & state[2]) ^ (state[1] & state[2]);
        final second = (sumZero + majority) & 0xffffffff;
        state
          ..setRange(1, 8, state.sublist(0, 7))
          ..[4] = (state[4] + first) & 0xffffffff
          ..[0] = (first + second) & 0xffffffff;
      }
      for (var index = 0; index < 8; index++) {
        hash[index] = (hash[index] + state[index]) & 0xffffffff;
      }
    }
    final result = ByteData(32);
    for (var index = 0; index < 8; index++) {
      result.setUint32(index * 4, hash[index]);
    }
    return result.buffer.asUint8List();
  }
}
