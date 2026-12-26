package org.androidtvps4.tvshim;

import android.app.Activity;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.os.Bundle;
import android.widget.Toast;

/**
 * TV home-screen shortcut for a phone-only app: shows up in the Android TV
 * launcher (LEANBACK_LAUNCHER + banner) and immediately starts the real app
 * named in the manifest meta-data "target". The target APK is never modified.
 */
public class Launch extends Activity {
    @Override
    protected void onCreate(Bundle state) {
        super.onCreate(state);
        String target = null;
        try {
            target = getPackageManager()
                    .getApplicationInfo(getPackageName(), PackageManager.GET_META_DATA)
                    .metaData.getString("target");
        } catch (Exception ignored) {
        }
        Intent launch = target == null ? null : getPackageManager().getLaunchIntentForPackage(target);
        if (launch != null) {
            launch.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
            startActivity(launch);
        } else {
            Toast.makeText(this, (target == null ? "app" : target) + " is not installed", Toast.LENGTH_LONG).show();
        }
        finish();
    }
}
