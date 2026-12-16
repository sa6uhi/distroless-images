import java.awt.Color;
import java.awt.Font;
import java.awt.FontMetrics;
import java.awt.Graphics2D;
import java.awt.GraphicsEnvironment;
import java.awt.image.BufferedImage;
import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.security.KeyStore;
import java.security.cert.X509Certificate;
import java.time.ZoneId;
import java.time.ZonedDateTime;
import java.util.Arrays;
import java.util.List;
import javax.net.ssl.TrustManager;
import javax.net.ssl.TrustManagerFactory;
import javax.net.ssl.X509TrustManager;

/**
 * Runtime smoke test executed inside distroless Java images.
 *
 * Usage: java -cp /tests SmokeTest <expected-java-major> [minimal|extra|full]
 */
public final class SmokeTest {

    private static final String EXPECTED_UID = "65532";
    private static final int MIN_TRUSTED_CAS = 50;
    private static final List<String> REQUIRED_ZONES = List.of(
        "UTC",
        "America/New_York",
        "Asia/Baku"
    );

    public static void main(String[] args) throws Exception {
        String expectedMajor = args.length > 0 ? args[0].trim() : null;
        String profile = args.length > 1 ? args[1].trim() : "minimal";

        System.out.println("=== Distroless Java Runtime Smoke Test (profile=" + profile + ") ===");

        checkJavaVersion(expectedMajor);
        checkNonRootUid();
        checkRootFilesystemImmutable();
        checkTmpWritable();
        checkTimezoneData();
        checkCaCertificates();

        if ("extra".equals(profile) || "full".equals(profile)) {
            checkHeadlessFontsAndRendering();
        }

        System.out.println("=== ALL SMOKE TESTS PASSED ===");
    }

    private static void checkJavaVersion(String expectedMajor) {
        String version = System.getProperty("java.version", "");
        int feature = Runtime.version().feature();

        if (expectedMajor != null && !expectedMajor.isEmpty()) {
            int expectedFeature = Integer.parseInt(expectedMajor);
            if (!version.startsWith(expectedMajor) || feature != expectedFeature) {
                fail("Java version mismatch: expected major " + expectedMajor
                    + ", got java.version=" + version + " (feature=" + feature + ")");
            }
        }

        pass("Java version: " + version + " (feature=" + feature
            + ", vendor=" + System.getProperty("java.vendor", "unknown") + ")");
    }

    private static void checkNonRootUid() throws IOException {
        Path procStatus = Path.of("/proc/self/status");
        List<String> lines = Files.readAllLines(procStatus, StandardCharsets.UTF_8);

        String realUid = null;
        String effectiveUid = null;
        for (String line : lines) {
            if (line.startsWith("Uid:")) {
                String[] parts = line.trim().split("\\s+");
                if (parts.length >= 3) {
                    realUid = parts[1];
                    effectiveUid = parts[2];
                }
                break;
            }
        }

        if (!EXPECTED_UID.equals(realUid) || !EXPECTED_UID.equals(effectiveUid)) {
            fail("Expected UID " + EXPECTED_UID + ", got real=" + realUid + " effective=" + effectiveUid);
        }

        String userName = System.getProperty("user.name", "unknown");
        pass("Non-root UID verified: real=" + realUid + ", effective=" + effectiveUid
            + " (user.name=" + userName + ")");
    }

    private static void checkRootFilesystemImmutable() {
        Path probe = Path.of("/.distroless-write-probe-" + ProcessHandle.current().pid());
        try {
            Files.createFile(probe);
            // Clean up if creation unexpectedly succeeded
            try {
                Files.deleteIfExists(probe);
            } catch (IOException ignored) {
                // Best-effort cleanup
            }
            fail("Root filesystem '/' is unexpectedly writable by UID " + EXPECTED_UID);
        } catch (IOException expected) {
            pass("Root filesystem '/' is not writable (" + expected.getClass().getSimpleName() + ")");
        }
    }

    private static void checkTmpWritable() throws IOException {
        Path tmpDir = Path.of("/tmp");
        Path tmpFile = Files.createTempFile(tmpDir, "distroless-smoke-", ".tmp");
        try {
            String payload = "distroless-smoke-ok";
            Files.writeString(tmpFile, payload, StandardCharsets.UTF_8);
            String readBack = Files.readString(tmpFile, StandardCharsets.UTF_8);
            if (!payload.equals(readBack)) {
                fail("/tmp read/write verification failed: got '" + readBack + "'");
            }
        } finally {
            Files.deleteIfExists(tmpFile);
        }
        pass("/tmp is writable (create, write, read, delete succeeded)");
    }

    private static void checkTimezoneData() {
        int availableZones = ZoneId.getAvailableZoneIds().size();
        if (availableZones < 100) {
            fail("Too few available timezones (" + availableZones + "); tzdata may be missing");
        }

        StringBuilder summary = new StringBuilder();
        for (int i = 0; i < REQUIRED_ZONES.size(); i++) {
            String zoneName = REQUIRED_ZONES.get(i);
            ZoneId zone = ZoneId.of(zoneName);
            ZonedDateTime now = ZonedDateTime.now(zone);
            if (i > 0) {
                summary.append(", ");
            }
            summary.append(zoneName).append("=").append(now.getOffset());
        }
        pass("tzdata verified (" + availableZones + " zones): " + summary);
    }

    private static void checkCaCertificates() throws Exception {
        TrustManagerFactory tmf = TrustManagerFactory.getInstance("PKIX");
        tmf.init((KeyStore) null);

        X509TrustManager x509TrustManager = null;
        for (TrustManager tm : tmf.getTrustManagers()) {
            if (tm instanceof X509TrustManager) {
                x509TrustManager = (X509TrustManager) tm;
                break;
            }
        }

        if (x509TrustManager == null) {
            fail("No default X509TrustManager found in PKIX TrustManagerFactory");
        }

        X509Certificate[] issuers = x509TrustManager.getAcceptedIssuers();
        if (issuers == null || issuers.length <= MIN_TRUSTED_CAS) {
            int count = issuers == null ? 0 : issuers.length;
            fail("Expected > " + MIN_TRUSTED_CAS + " trusted root CAs, found " + count);
        }

        pass("CA certificates verified: " + issuers.length + " trusted root CAs loaded (offline PKIX)");
    }

    private static void checkHeadlessFontsAndRendering() {
        System.setProperty("java.awt.headless", "true");
        GraphicsEnvironment ge = GraphicsEnvironment.getLocalGraphicsEnvironment();
        String[] families = ge.getAvailableFontFamilyNames();
        if (families == null || families.length == 0) {
            fail("No system font families discovered via fontconfig");
        }

        List<String> familyList = Arrays.asList(families);
        boolean hasDejaVu = familyList.stream().anyMatch(f -> f.toLowerCase().contains("dejavu"));
        boolean hasLiberation = familyList.stream().anyMatch(f -> f.toLowerCase().contains("liberation"));
        if (!hasDejaVu || !hasLiberation) {
            fail("Expected DejaVu and Liberation font families, found: " + familyList);
        }

        BufferedImage image = new BufferedImage(240, 60, BufferedImage.TYPE_INT_RGB);
        Graphics2D g2d = image.createGraphics();
        try {
            g2d.setColor(Color.WHITE);
            g2d.fillRect(0, 0, 240, 60);
            g2d.setColor(Color.BLACK);
            Font font = new Font("DejaVu Sans", Font.PLAIN, 14);
            g2d.setFont(font);
            FontMetrics metrics = g2d.getFontMetrics();
            int width = metrics.stringWidth("Distroless PDF & POI OK");
            if (width <= 0) {
                fail("FontMetrics.stringWidth returned non-positive width: " + width);
            }
            g2d.drawString("Distroless PDF & POI OK", 10, 35);
            pass("Headless AWT fonts and rendering verified (" + families.length
                + " families, DejaVu + Liberation, width=" + width + "px)");
        } finally {
            g2d.dispose();
        }
    }

    private static void pass(String message) {
        System.out.println("  [PASS] " + message);
    }

    private static void fail(String message) {
        System.err.println("  [FAIL] " + message);
        System.exit(1);
    }
}
