package com.lanclip.app;

import com.journeyapps.barcodescanner.CaptureActivity;
import com.journeyapps.barcodescanner.DecoratedBarcodeView;
import com.journeyapps.barcodescanner.ViewfinderView;

/**
 * Portrait QR scanner for the pair screen.
 *
 * <p>The stock zxing CaptureActivity is declared sensorLandscape and its viewfinder draws an
 * animated red laser line. LanClip is a portrait app, so we keep the scanner in portrait and hide
 * that laser while keeping the framing box, mask and result-point feedback.</p>
 */
public class PortraitCaptureActivity extends CaptureActivity {

    @Override
    protected DecoratedBarcodeView initializeContent() {
        DecoratedBarcodeView view = super.initializeContent();
        ViewfinderView viewFinder = view.getViewFinder();
        if (viewFinder != null) {
            viewFinder.setLaserVisibility(false);
        }
        return view;
    }
}
