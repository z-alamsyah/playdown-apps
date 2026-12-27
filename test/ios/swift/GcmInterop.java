// The Android side of the sealed format, with the same javax.crypto calls as
// PdPlatformChannel.kt ("AES/GCM/NoPadding", 12-byte IV, 128-bit tag,
// base64(iv ‖ ciphertext+tag)), but with a raw test key instead of the
// Keystore key. run_core_test.sh uses it to prove that a value sealed by the
// Swift code opens on Android's format and the other way round.
//   java GcmInterop.java seal <keyhex> <plain>
//   java GcmInterop.java unseal <keyhex> <boxed>   -> plain or "<nil>"
import java.nio.charset.StandardCharsets;
import java.security.SecureRandom;
import java.util.Base64;
import javax.crypto.AEADBadTagException;
import javax.crypto.Cipher;
import javax.crypto.spec.GCMParameterSpec;
import javax.crypto.spec.SecretKeySpec;

public class GcmInterop {
  static byte[] hex(String s) {
    byte[] out = new byte[s.length() / 2];
    for (int i = 0; i < out.length; i++) out[i] = (byte) Integer.parseInt(s.substring(2 * i, 2 * i + 2), 16);
    return out;
  }

  public static void main(String[] a) throws Exception {
    SecretKeySpec key = new SecretKeySpec(hex(a[1]), "AES");
    if (a[0].equals("seal")) {
      byte[] iv = new byte[12];
      new SecureRandom().nextBytes(iv);
      Cipher c = Cipher.getInstance("AES/GCM/NoPadding");
      c.init(Cipher.ENCRYPT_MODE, key, new GCMParameterSpec(128, iv));
      byte[] ct = c.doFinal(a[2].getBytes(StandardCharsets.UTF_8));
      byte[] out = new byte[iv.length + ct.length];
      System.arraycopy(iv, 0, out, 0, iv.length);
      System.arraycopy(ct, 0, out, iv.length, ct.length);
      System.out.println(Base64.getEncoder().encodeToString(out));
    } else {
      byte[] raw = Base64.getDecoder().decode(a[2]);
      if (raw.length <= 12) {
        System.out.println("<nil>");
        return;
      }
      Cipher c = Cipher.getInstance("AES/GCM/NoPadding");
      c.init(Cipher.DECRYPT_MODE, key, new GCMParameterSpec(128, raw, 0, 12));
      try {
        System.out.println(new String(c.doFinal(raw, 12, raw.length - 12), StandardCharsets.UTF_8));
      } catch (AEADBadTagException e) {
        System.out.println("<nil>");
      }
    }
  }
}
