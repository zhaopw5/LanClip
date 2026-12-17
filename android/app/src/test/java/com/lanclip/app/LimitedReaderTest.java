package com.lanclip.app;

import static org.junit.Assert.assertArrayEquals;
import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertTrue;
import static org.junit.Assert.fail;

import org.junit.Test;

import java.io.ByteArrayInputStream;
import java.io.IOException;
import java.io.InputStream;
import java.nio.charset.StandardCharsets;

/**
 * Covers the 40 MiB JSON response cap, exact byte accounting and the over-limit path that
 * ApiClient turns into BAD_RESPONSE + a net.log line.
 */
public class LimitedReaderTest {

    /** Deterministic stream of arbitrary length without allocating the whole payload. */
    private static final class RepeatingStream extends InputStream {
        private final long size;
        private long position;

        RepeatingStream(long size) {
            this.size = size;
        }

        @Override
        public int read() {
            if (position >= size) {
                return -1;
            }
            int value = (int) ((position * 31L) & 0xFFL);
            position++;
            return value;
        }

        @Override
        public int read(byte[] buffer, int offset, int length) {
            if (position >= size) {
                return -1;
            }
            int count = (int) Math.min(length, size - position);
            for (int i = 0; i < count; i++) {
                buffer[offset + i] = (byte) (((position + i) * 31L) & 0xFFL);
            }
            position += count;
            return count;
        }
    }

    @Test
    public void acceptsPayloadOfExactlyTheLimit() throws Exception {
        byte[] data = "0123456789".getBytes(StandardCharsets.UTF_8);
        assertArrayEquals(data, LimitedReader.read(new ByteArrayInputStream(data), data.length));
    }

    @Test
    public void rejectsPayloadOneByteOverTheLimitAndReportsExactCounts() throws Exception {
        byte[] data = "0123456789A".getBytes(StandardCharsets.UTF_8);
        try {
            LimitedReader.read(new ByteArrayInputStream(data), 10);
            fail("an 11-byte payload must not pass a 10-byte cap");
        } catch (LimitedReader.TooLargeException expected) {
            assertEquals(11L, expected.bytesRead);
            assertEquals(10L, expected.limitBytes);
            assertTrue(expected.getMessage().contains("10"));
        }
    }

    @Test
    public void countsBytesCorrectlyAcrossTheInternal16KiBBuffer() throws Exception {
        byte[] data = new byte[16385];
        for (int i = 0; i < data.length; i++) {
            data[i] = (byte) (i & 0xFF);
        }
        // 16 KiB + 1 byte trips a 16 KiB cap; the reported count includes the crossing chunk.
        try {
            LimitedReader.read(new ByteArrayInputStream(data), 16384);
            fail("16385 bytes must trip a 16384-byte cap");
        } catch (LimitedReader.TooLargeException expected) {
            assertEquals(16385L, expected.bytesRead);
            assertEquals(16384L, expected.limitBytes);
        }
        // The same payload is accepted when the cap is exactly its size.
        byte[] accepted = LimitedReader.read(new ByteArrayInputStream(data), 16385);
        assertEquals(16385, accepted.length);
        assertArrayEquals(data, accepted);
    }

    @Test
    public void readsTwentyFiveMiBWithoutTheOld24MiBCap() throws Exception {
        // Regression: 24 MiB used to be the JSON cap. A 25 MiB response must now be read fully
        // under the 40 MiB cap (the stream rejects any read beyond its declared size, so a
        // truncated/early-stop implementation would fail this assertion).
        long size = 25L * 1024L * 1024L + 123L;
        byte[] payload = LimitedReader.read(new RepeatingStream(size), ApiLimits.MAX_JSON_BYTES);
        assertEquals(size, payload.length);
        assertEquals((byte) 0, payload[0]);
        assertEquals((byte) (((size - 1) * 31L) & 0xFFL), payload[payload.length - 1]);
        assertEquals((byte) (((size - 7) * 31L) & 0xFFL), payload[payload.length - 7]);
    }

    @Test
    public void fortyMiBCapIsStillAFirmUpperBound() throws Exception {
        try {
            LimitedReader.read(new RepeatingStream(ApiLimits.MAX_JSON_BYTES + 1L), ApiLimits.MAX_JSON_BYTES);
            fail("a stream larger than the 40 MiB cap must be rejected");
        } catch (LimitedReader.TooLargeException expected) {
            assertEquals(ApiLimits.MAX_JSON_BYTES, expected.limitBytes);
            assertTrue("must abort as soon as the cap is crossed", expected.bytesRead > ApiLimits.MAX_JSON_BYTES);
            assertTrue("must not buffer far beyond the cap",
                    expected.bytesRead <= ApiLimits.MAX_JSON_BYTES + 16L * 1024L);
        }
    }

    @Test
    public void jsonCapIs40MiBAndMediaCapStays24MiB() {
        assertEquals(40L * 1024L * 1024L, ApiLimits.MAX_JSON_BYTES);
        assertEquals(24L * 1024L * 1024L, ApiLimits.MAX_MEDIA_BYTES);
        // Worst-case 50 clips (100k UTF-16 chars each) is roughly 15 MB even when escaped.
        assertTrue(ApiLimits.MAX_JSON_BYTES >= 40L * 1000L * 1000L);
        assertTrue(ApiLimits.MAX_JSON_BYTES > 24L * 1024L * 1024L);
        assertTrue(ApiLimits.MAX_MEDIA_BYTES >= 10L * 1024L * 1024L);
    }

    @Test
    public void emptyAndNullStreamsAreSafe() throws Exception {
        assertEquals(0, LimitedReader.read(new ByteArrayInputStream(new byte[0]), 10L).length);
        assertEquals(0, LimitedReader.read(null, 10L).length);
    }
}
