package com.lanclip.app;

import static org.junit.Assert.assertArrayEquals;
import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNull;
import static org.junit.Assert.assertTrue;

import org.junit.Test;

public class ImageMathTest {

    @Test
    public void scaleToMaxSideFitsLongSideWithoutUpscaling() {
        assertArrayEquals(new int[]{2560, 2048}, ImageMath.scaleToMaxSide(5000, 4000, 2560));
        assertArrayEquals(new int[]{1440, 2560}, ImageMath.scaleToMaxSide(3000, 5333, 2560));
        assertArrayEquals(new int[]{1280, 720}, ImageMath.scaleToMaxSide(1280, 720, 2560));
        assertArrayEquals(new int[]{2560, 2560}, ImageMath.scaleToMaxSide(2560, 2560, 2560));
        assertArrayEquals(new int[]{0, 0}, ImageMath.scaleToMaxSide(0, 0, 2560));
        assertArrayEquals(new int[]{0, 0}, ImageMath.scaleToMaxSide(-1, 100, 2560));
        int[] tiny = ImageMath.scaleToMaxSide(1, 10000, 2560);
        assertEquals(2560, Math.max(tiny[0], tiny[1]));
        assertTrue(tiny[0] >= 1);
    }

    @Test
    public void decodeSampleSizeBoundsDecodedLongSide() {
        assertEquals(1, ImageMath.decodeSampleSize(1000, 800, 3840));
        assertEquals(1, ImageMath.decodeSampleSize(3840, 2160, 3840));
        assertEquals(2, ImageMath.decodeSampleSize(5000, 4000, 3840));
        assertEquals(4, ImageMath.decodeSampleSize(8000, 6000, 3840));
        assertEquals(4, ImageMath.decodeSampleSize(10000, 10000, 3840));
        assertEquals(16, ImageMath.decodeSampleSize(40000, 30000, 3840));
        assertEquals(1, ImageMath.decodeSampleSize(0, 100, 3840));
        // The sampled long side never exceeds the decode budget.
        for (int side : new int[]{3841, 4096, 5000, 7680, 8192, 12000, 20000}) {
            int sample = ImageMath.decodeSampleSize(side, side / 2, 3840);
            assertTrue("side=" + side + " sample=" + sample, side / sample <= 3840);
        }
    }

    @Test
    public void mimeSniffingFromMagicBytes() {
        byte[] png = {(byte) 0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0, 0};
        byte[] jpeg = {(byte) 0xFF, (byte) 0xD8, (byte) 0xFF, (byte) 0xE0, 0, 0};
        byte[] gif = {'G', 'I', 'F', '8', '9', 'a'};
        assertEquals("image/png", ImageMath.mimeOf(png));
        assertEquals("image/jpeg", ImageMath.mimeOf(jpeg));
        assertTrue(ImageMath.isPng(png));
        assertTrue(ImageMath.isJpeg(jpeg));
        assertFalse(ImageMath.isPng(jpeg));
        assertFalse(ImageMath.isJpeg(png));
        assertNull(ImageMath.mimeOf(gif));
        assertNull(ImageMath.mimeOf(new byte[0]));
        assertNull(ImageMath.mimeOf(null));
    }
}
