package tw.edu.fcu.campus.notify;

import org.junit.jupiter.api.Test;

import java.security.KeyPair;
import java.security.KeyPairGenerator;
import java.security.PrivateKey;
import java.security.spec.ECGenParameterSpec;
import java.util.Base64;

import static org.junit.jupiter.api.Assertions.*;

/** 推播金鑰：APNS_KEY 直接放 .p8 內容時，換行被換成空白或「\n」兩個字也讀得到；只有 APNS_KEY 也算設定好了。 */
class ApnsKeyTest {

    private static KeyPair newKey() throws Exception {
        KeyPairGenerator g = KeyPairGenerator.getInstance("EC");
        g.initialize(new ECGenParameterSpec("secp256r1"));
        return g.generateKeyPair();
    }

    private static String pem(KeyPair kp, String newline) {
        String b64 = Base64.getEncoder().encodeToString(kp.getPrivate().getEncoded());
        StringBuilder lines = new StringBuilder();
        for (int i = 0; i < b64.length(); i += 64) lines.append(b64, i, Math.min(b64.length(), i + 64)).append(newline);
        return "-----BEGIN PRIVATE KEY-----" + newline + lines + "-----END PRIVATE KEY-----";
    }

    @Test
    void readsKeyWithRealNewlinesSpacesOrEscapedNewlines() throws Exception {
        KeyPair kp = newKey();
        for (String nl : new String[]{"\n", " ", "\\n", "\r\n"}) {
            PrivateKey k = ApnsSender.parseKey(pem(kp, nl));
            assertArrayEquals(kp.getPrivate().getEncoded(), k.getEncoded(), "換行寫成「" + nl.replace("\n", "↵").replace("\r", "␍") + "」時讀錯");
        }
    }

    @Test
    void keyContentAloneCountsAsConfigured() {
        assertTrue(new ApnsSender("", "-----BEGIN PRIVATE KEY----- AAAA -----END PRIVATE KEY-----", "KEYID", "TEAMID", "x", false).configured());
        assertTrue(new ApnsSender("/tmp/key.p8", "", "KEYID", "TEAMID", "x", false).configured());
        assertFalse(new ApnsSender("", "", "KEYID", "TEAMID", "x", false).configured(), "沒有金鑰不算設定好");
        assertFalse(new ApnsSender("", "abc", "", "TEAMID", "x", false).configured(), "沒有 Key ID 不算設定好");
    }
}
