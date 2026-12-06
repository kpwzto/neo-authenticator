package app.meridian.authenticator.neon;

import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.util.Arrays;

/**
 * PBKDF2-HMAC-SHA-256 over raw password bytes (the UTF-8 the Dart side already
 * produced), so the result matches CommonCrypto, CNG and WebCrypto exactly.
 *
 * <p>The HMAC key pads are hashed once; every later round is then just two
 * SHA-256 compressions on 32-byte messages, which keeps 600 000 rounds fast
 * without going through PBEKeySpec's char[] conversion.
 */
final class Pbkdf2 {
    private Pbkdf2() {}

    private static final int[] K = {
        0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
        0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
        0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
        0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
        0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
        0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
        0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
        0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
    };

    private static final int[] IV = {
        0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a, 0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19,
    };

    static byte[] derive(byte[] password, byte[] salt, int iterations, int length) throws NoSuchAlgorithmException {
        if (iterations < 1 || length < 1) throw new IllegalArgumentException("iterations/length");
        MessageDigest sha = MessageDigest.getInstance("SHA-256");
        byte[] key = password.length > 64 ? sha.digest(password) : password;

        byte[] ipad = new byte[64];
        byte[] opad = new byte[64];
        for (int i = 0; i < 64; i++) {
            int b = i < key.length ? key[i] : 0;
            ipad[i] = (byte) (b ^ 0x36);
            opad[i] = (byte) (b ^ 0x5c);
        }
        int[] w = new int[64];
        int[] inner = IV.clone();
        int[] outer = IV.clone();
        compress(inner, words(ipad, w), w);
        compress(outer, words(opad, w), w);

        byte[] out = new byte[length];
        int[] u = new int[8];
        int[] t = new int[8];
        int[] state = new int[8];
        for (int block = 1, offset = 0; offset < length; block++, offset += 32) {
            // U1 = HMAC(P, salt || INT(block)): variable length, so plain MessageDigest.
            sha.reset();
            sha.update(ipad);
            sha.update(salt);
            sha.update(new byte[] {(byte) (block >>> 24), (byte) (block >>> 16), (byte) (block >>> 8), (byte) block});
            byte[] innerHash = sha.digest();
            sha.update(opad);
            sha.update(innerHash);
            byte[] first = sha.digest();
            for (int i = 0; i < 8; i++) {
                u[i] = ((first[i * 4] & 0xff) << 24) | ((first[i * 4 + 1] & 0xff) << 16)
                        | ((first[i * 4 + 2] & 0xff) << 8) | (first[i * 4 + 3] & 0xff);
            }
            System.arraycopy(u, 0, t, 0, 8);

            // U2..Uc: HMAC of a 32-byte message = one compression from each precomputed pad state.
            for (int round = 1; round < iterations; round++) {
                System.arraycopy(inner, 0, state, 0, 8);
                padded(u, w);
                compress(state, w, w);
                System.arraycopy(state, 0, u, 0, 8);
                System.arraycopy(outer, 0, state, 0, 8);
                padded(u, w);
                compress(state, w, w);
                System.arraycopy(state, 0, u, 0, 8);
                for (int i = 0; i < 8; i++) t[i] ^= u[i];
            }

            for (int i = 0; i < 32 && offset + i < length; i++) {
                out[offset + i] = (byte) (t[i >>> 2] >>> (24 - 8 * (i & 3)));
            }
        }
        Arrays.fill(ipad, (byte) 0);
        Arrays.fill(opad, (byte) 0);
        Arrays.fill(inner, 0);
        Arrays.fill(outer, 0);
        Arrays.fill(u, 0);
        Arrays.fill(t, 0);
        Arrays.fill(state, 0);
        Arrays.fill(w, 0);
        return out;
    }

    private static int[] words(byte[] block, int[] w) {
        for (int i = 0; i < 16; i++) {
            w[i] = ((block[i * 4] & 0xff) << 24) | ((block[i * 4 + 1] & 0xff) << 16)
                    | ((block[i * 4 + 2] & 0xff) << 8) | (block[i * 4 + 3] & 0xff);
        }
        return w;
    }

    /** A 32-byte message after a 64-byte pad block: 0x80, zeros, bit length 768. */
    private static void padded(int[] digest, int[] w) {
        System.arraycopy(digest, 0, w, 0, 8);
        w[8] = 0x80000000;
        for (int i = 9; i < 15; i++) w[i] = 0;
        w[15] = (64 + 32) * 8;
    }

    /** SHA-256 compression of w[0..15] into state; w is reused as the 64-word schedule. */
    private static void compress(int[] state, int[] block, int[] w) {
        if (block != w) System.arraycopy(block, 0, w, 0, 16);
        for (int i = 16; i < 64; i++) {
            int x = w[i - 15];
            int y = w[i - 2];
            int s0 = Integer.rotateRight(x, 7) ^ Integer.rotateRight(x, 18) ^ (x >>> 3);
            int s1 = Integer.rotateRight(y, 17) ^ Integer.rotateRight(y, 19) ^ (y >>> 10);
            w[i] = w[i - 16] + s0 + w[i - 7] + s1;
        }
        int a = state[0], b = state[1], c = state[2], d = state[3];
        int e = state[4], f = state[5], g = state[6], h = state[7];
        for (int i = 0; i < 64; i++) {
            int t1 = h + (Integer.rotateRight(e, 6) ^ Integer.rotateRight(e, 11) ^ Integer.rotateRight(e, 25))
                    + ((e & f) ^ (~e & g)) + K[i] + w[i];
            int t2 = (Integer.rotateRight(a, 2) ^ Integer.rotateRight(a, 13) ^ Integer.rotateRight(a, 22))
                    + ((a & b) ^ (a & c) ^ (b & c));
            h = g;
            g = f;
            f = e;
            e = d + t1;
            d = c;
            c = b;
            b = a;
            a = t1 + t2;
        }
        state[0] += a;
        state[1] += b;
        state[2] += c;
        state[3] += d;
        state[4] += e;
        state[5] += f;
        state[6] += g;
        state[7] += h;
    }
}
