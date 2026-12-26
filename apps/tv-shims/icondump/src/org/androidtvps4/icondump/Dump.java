package org.androidtvps4.icondump;

import android.app.Activity;
import android.graphics.Bitmap;
import android.graphics.Canvas;
import android.graphics.drawable.Drawable;
import android.os.Bundle;
import java.io.FileOutputStream;

/** Renders installed apps' launcher icons (as the launcher would) to PNG files in
 *  this app's files dir, for use on TV shortcut banners. Run via
 *  am start -n org.androidtvps4.icondump/.Dump --es pkgs a.b.c,d.e.f */
public class Dump extends Activity {
    @Override
    protected void onCreate(Bundle state) {
        super.onCreate(state);
        String pkgs = getIntent().getStringExtra("pkgs");
        if (pkgs != null) {
            for (String p : pkgs.split(",")) {
                try {
                    Drawable d = getPackageManager().getApplicationIcon(p);
                    Bitmap b = Bitmap.createBitmap(432, 432, Bitmap.Config.ARGB_8888);
                    d.setBounds(0, 0, 432, 432);
                    d.draw(new Canvas(b));
                    FileOutputStream out = openFileOutput(p + ".png", MODE_PRIVATE);
                    b.compress(Bitmap.CompressFormat.PNG, 100, out);
                    out.close();
                } catch (Exception ignored) {
                }
            }
        }
        finish();
    }
}
