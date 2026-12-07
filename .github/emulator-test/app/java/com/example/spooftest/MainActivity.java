package com.example.spooftest;

import android.app.Activity;
import android.net.Uri;
import android.os.Bundle;
import android.os.Parcelable;
import android.util.Log;
import android.widget.TextView;

/**
 * Asks microG for the accounts of the device, which it only gives to an app it takes for a
 * Google app, and logs whether it did. The app holds no permission.
 */
public class MainActivity extends Activity {
    private static final String TAG = "SpoofTest";

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        TextView view = new TextView(this);
        setContentView(view);

        String result;
        try {
            Bundle bundle = getContentResolver().call(
                    Uri.parse("content://app.revanced.android.gms.auth.accounts"), "get_accounts", "app.revanced", null);
            Parcelable[] accounts = bundle == null ? null : bundle.getParcelableArray("accounts");
            result = "RESULT_OK accounts=" + (accounts == null ? "null" : String.valueOf(accounts.length));
        } catch (Throwable e) {
            result = "RESULT_DENIED " + e;
        }
        Log.i(TAG, getPackageName() + " " + result);
        view.setText(result);
    }
}
