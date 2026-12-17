package com.lanclip.app;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;
import static org.junit.Assert.fail;

import org.junit.Test;

import java.net.URLEncoder;
import java.nio.charset.StandardCharsets;

public class PairLinkTest {

    @Test
    public void parsesProtocolExample() throws Exception {
        PairLink link = PairLink.parse("lanclip://pair?host=192.168.137.1&port=8765&code=123456&name=MY-PC");
        assertEquals("192.168.137.1", link.host);
        assertEquals(8765, link.port);
        assertEquals("123456", link.code);
        assertEquals("MY-PC", link.name);
        assertEquals("192.168.137.1:8765", link.toAddress().hostPort());
    }

    @Test
    public void acceptsUrlEncodedNameAndAnyParameterOrder() throws Exception {
        String encoded = URLEncoder.encode("小明的电脑", StandardCharsets.UTF_8.name()).replace("+", "%20");
        PairLink link = PairLink.parse("lanclip://pair?name=" + encoded + "&code=654321&port=9001&host=10.0.0.8");
        assertEquals("10.0.0.8", link.host);
        assertEquals(9001, link.port);
        assertEquals("654321", link.code);
        assertEquals("小明的电脑", link.name);
    }

    @Test
    public void nameIsOptional() throws Exception {
        PairLink link = PairLink.parse("lanclip://pair?host=192.168.1.2&port=8765&code=000000");
        assertEquals("", link.name);
    }

    @Test
    public void rejectsForeignOrMalformedPayloads() {
        String[] bad = {
                null,
                "",
                "https://example.com/pair?host=1.2.3.4&port=8765&code=123456",
                "lanclip://other?host=1.2.3.4&port=8765&code=123456",
                "lanclip://pair?port=8765&code=123456",
                "lanclip://pair?host=1.2.3.4&code=123456",
                "lanclip://pair?host=1.2.3.4&port=8765",
                "lanclip://pair?host=1.2.3.4&port=0&code=123456",
                "lanclip://pair?host=1.2.3.4&port=65536&code=123456",
                "lanclip://pair?host=1.2.3.4&port=abc&code=123456",
                "lanclip://pair?host=1.2.3.4&port=8765&code=12345",
                "lanclip://pair?host=1.2.3.4&port=8765&code=1234567",
                "lanclip://pair?host=1.2.3.4&port=8765&code=12a456",
                "lanclip://pair?host=bad host&port=8765&code=123456",
                "lanclip://pair?host=evil/path&port=8765&code=123456"
        };
        for (String raw : bad) {
            try {
                PairLink.parse(raw);
                fail("expected rejection for: " + raw);
            } catch (PairLink.InvalidPairLinkException expected) {
                // expected
            }
        }
    }

    @Test
    public void manualAddressParsing() {
        ServerAddress a = ServerAddress.parseManual("192.168.137.1:8765");
        assertEquals("192.168.137.1", a.host);
        assertEquals(8765, a.port);

        ServerAddress b = ServerAddress.parseManual(" 192.168.137.1 ");
        assertEquals(8765, b.port);
        assertEquals("http://192.168.137.1:8765", b.baseUrl());

        ServerAddress c = ServerAddress.parseManual("http://my-pc.local:9000/");
        assertEquals("my-pc.local", c.host);
        assertEquals(9000, c.port);
        assertEquals("my-pc.local:9000", c.hostPort());

        ServerAddress d = ServerAddress.parseManual("[fd00::1]:8765");
        assertEquals("fd00::1", d.host);
        assertEquals(8765, d.port);
        assertEquals("http://[fd00::1]:8765", d.baseUrl());
    }

    @Test
    public void manualAddressRejectsBadInput() {
        String[] bad = {"", "   ", "https://192.168.1.2:8765", "192.168.1.2:", "192.168.1.2:abc",
                "192.168.1.2:0", "192.168.1.2:70000", "192.168.1.2:8765:1", "bad host",
                "http://", "[fd00::1"};
        for (String raw : bad) {
            try {
                ServerAddress.parseManual(raw);
                fail("expected rejection for: " + raw);
            } catch (IllegalArgumentException expected) {
                // expected
            }
        }
        assertTrue(ServerAddress.isValidHost("192.168.137.1"));
        assertTrue(ServerAddress.isValidHost("my-pc.local"));
        assertFalse(ServerAddress.isValidHost("bad host"));
        assertFalse(ServerAddress.isValidHost("a/b"));
        assertFalse(ServerAddress.isValidHost("-leading"));
        assertFalse(ServerAddress.isValidHost(""));
    }
}
