package com.eaglex.cbs.devops;

import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.security.KeyFactory;
import java.security.KeyPair;
import java.security.KeyPairGenerator;
import java.security.PrivateKey;
import java.security.Signature;
import java.security.spec.PKCS8EncodedKeySpec;
import java.time.LocalDate;
import java.util.Base64;

/**
 * VENDOR-ONLY license tool. Run with a Java 21+ JDK, no build needed:
 *
 *   Generate your one vendor key pair (do this ONCE, keep the private key offline forever):
 *     java license/com/eaglex/cbs/devops/IssueLicense.java keygen .license-vendor
 *       -> writes vendor-private.key and vendor-public.key, and prints the public key to embed
 *          in LicenseVerifier.VENDOR_PUBLIC_KEY_B64.
 *
 *   Issue a license for one client machine (after they send you their fingerprint):
 *     java license/com/eaglex/cbs/devops/IssueLicense.java issue .license-vendor/vendor-private.key GURUMAULI <fingerprint> 2027-03-31 license.key
 *
 * The signed payload is byte-for-byte identical to License.canonicalBytes() in the app, so the
 * app verifies what this tool signs. Never commit or ship vendor-private.key.
 */
public final class IssueLicense {

    public static void main(String[] args) throws Exception {
        if (args.length == 0) {
            usage();
            return;
        }
        switch (args[0]) {
            case "keygen" -> keygen(args);
            case "issue" -> issue(args);
            default -> usage();
        }
    }

    private static void keygen(String[] args) throws Exception {
        Path dir = Path.of(args.length > 1 ? args[1] : ".");
        Files.createDirectories(dir);
        KeyPairGenerator generator = KeyPairGenerator.getInstance("Ed25519");
        KeyPair pair = generator.generateKeyPair();
        String privateB64 = Base64.getEncoder().encodeToString(pair.getPrivate().getEncoded());
        String publicB64 = Base64.getEncoder().encodeToString(pair.getPublic().getEncoded());
        Files.writeString(dir.resolve("vendor-private.key"), privateB64, StandardCharsets.UTF_8);
        Files.writeString(dir.resolve("vendor-public.key"), publicB64, StandardCharsets.UTF_8);
        System.out.println("Wrote vendor-private.key and vendor-public.key in " + dir.toAbsolutePath());
        System.out.println();
        System.out.println("Embed this public key in LicenseVerifier.VENDOR_PUBLIC_KEY_B64:");
        System.out.println(publicB64);
    }

    private static void issue(String[] args) throws Exception {
        if (args.length < 6) {
            System.out.println("issue needs: <vendor-private.key> <clientId> <fingerprint> <expires YYYY-MM-DD> <out license.key>");
            return;
        }
        PrivateKey privateKey = loadPrivateKey(args[1]);
        String clientId = args[2];
        String fingerprint = args[3];
        LocalDate expires = LocalDate.parse(args[4]);
        Path out = Path.of(args[5]);
        LocalDate issued = LocalDate.now();

        String payload = "clientId=" + clientId + "\n"
                + "fingerprint=" + fingerprint + "\n"
                + "issued=" + issued + "\n"
                + "expires=" + expires + "\n";

        Signature signature = Signature.getInstance("Ed25519");
        signature.initSign(privateKey);
        signature.update(payload.getBytes(StandardCharsets.UTF_8));
        String signatureB64 = Base64.getEncoder().encodeToString(signature.sign());

        String license = "# coBank license - do not edit (any edit invalidates the signature)\n"
                + payload + "signature=" + signatureB64 + "\n";
        Files.writeString(out, license, StandardCharsets.UTF_8);

        System.out.println("Wrote " + out.toAbsolutePath());
        System.out.println("  client     : " + clientId);
        System.out.println("  fingerprint: " + fingerprint);
        System.out.println("  issued     : " + issued);
        System.out.println("  expires    : " + expires);
    }

    private static PrivateKey loadPrivateKey(String file) throws Exception {
        byte[] keyBytes = Base64.getDecoder().decode(Files.readString(Path.of(file)).trim());
        return KeyFactory.getInstance("Ed25519").generatePrivate(new PKCS8EncodedKeySpec(keyBytes));
    }

    private static void usage() {
        System.out.println("""
                coBank license tool (VENDOR ONLY - keep vendor-private.key secret and offline)

                  java license/com/eaglex/cbs/devops/IssueLicense.java keygen [dir]
                      Generate the vendor key pair once. Prints the public key to embed in the app.

                  java license/com/eaglex/cbs/devops/IssueLicense.java issue <vendor-private.key> <clientId> <fingerprint> <expires YYYY-MM-DD> <out license.key>
                      Issue one node-locked license for a client machine.

                The client gets their <fingerprint> by running:  app.jar --print-fingerprint
                """);
    }

    private IssueLicense() {
    }
}
