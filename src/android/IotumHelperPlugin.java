package com.iotum.iotumhelper;

import org.apache.cordova.CallbackContext;
import org.apache.cordova.CordovaPlugin;
import org.apache.cordova.PluginResult;
import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;
import android.app.Activity;
import android.app.NotificationManager;
import android.content.Context;
import android.os.Build;
import android.util.Log;
import android.view.View;
import android.view.ViewGroup;
import android.view.WindowInsets;

import java.util.HashMap;
import java.util.Map;

public class IotumHelperPlugin extends CordovaPlugin {

    private static final String TAG = "IotumHelper";
    private final Map<String, CallbackContext> navigationWatchers = new HashMap<>();
    private View navigationInsetsView;
    private Boolean bottomButtonNavigation;

    @Override
    public boolean execute(String action, JSONArray args, CallbackContext callbackContext) throws JSONException {
        if (action.equals("getFocusStatus") || action.equals("requestFocusStatusAuthorization")) {
            getFocusStatus(callbackContext);
            return true;
        }
        if (action.equals("log")) {
            String message = args.getString(0);
            if (message != null && !message.isEmpty()) {
                logMessage(message);
            }
            return true;
        }
        if (action.equals("moveToBackground")) {
            moveToBackground(callbackContext);
            return true;
        }
        if (action.equals("watchBottomButtonNavigation")) {
            String id = args.getString(0);
            cordova.getActivity().runOnUiThread(() -> watchBottomButtonNavigation(id, callbackContext));
            return true;
        }
        if (action.equals("unwatchBottomButtonNavigation")) {
            String id = args.getString(0);
            cordova.getActivity().runOnUiThread(() -> {
                CallbackContext watcher = navigationWatchers.remove(id);
                if (watcher != null) {
                    finishNavigationWatcher(watcher);
                }
                if (navigationWatchers.isEmpty()) {
                    removeNavigationInsetsView();
                }
            });
            return true;
        }
        return false;
    }

    private void watchBottomButtonNavigation(String id, CallbackContext callback) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) {
            callback.sendPluginResult(new PluginResult(PluginResult.Status.OK, false));
            return;
        }
        if (navigationWatchers.containsKey(id)) {
            callback.error("Navigation watcher already exists");
            return;
        }
        navigationWatchers.put(id, callback);
        if (navigationInsetsView != null) {
            if (bottomButtonNavigation != null) {
                sendNavigationState(callback, bottomButtonNavigation);
            }
            return;
        }

        Activity activity = cordova.getActivity();
        // A separate view observes insets without replacing Cordova's or the WebView's listener.
        View observer = new View(activity);
        observer.setImportantForAccessibility(View.IMPORTANT_FOR_ACCESSIBILITY_NO);
        navigationInsetsView = observer;
        observer.setOnApplyWindowInsetsListener((view, insets) -> {
            updateBottomButtonNavigation(view);
            return insets;
        });
        activity.addContentView(observer, new ViewGroup.LayoutParams(0, 0));
        updateBottomButtonNavigation(observer);
        observer.requestApplyInsets();
    }

    private void updateBottomButtonNavigation(View view) {
        // Child-dispatched insets may already have had the navigation bar subtracted.
        WindowInsets insets = view.getRootWindowInsets();
        if (insets == null) {
            return;
        }
        boolean hasBottomButtons = insets.getInsets(WindowInsets.Type.navigationBars()).bottom > 0
                && insets.getInsets(WindowInsets.Type.tappableElement()).bottom > 0;
        if (bottomButtonNavigation == null || bottomButtonNavigation != hasBottomButtons) {
            bottomButtonNavigation = hasBottomButtons;
            for (CallbackContext callback : navigationWatchers.values()) {
                sendNavigationState(callback, hasBottomButtons);
            }
        }
    }

    private static void sendNavigationState(CallbackContext callback, boolean value) {
        PluginResult result = new PluginResult(PluginResult.Status.OK, value);
        result.setKeepCallback(true);
        callback.sendPluginResult(result);
    }

    private static void finishNavigationWatcher(CallbackContext callback) {
        callback.sendPluginResult(new PluginResult(PluginResult.Status.NO_RESULT));
    }

    private void removeNavigationInsetsView() {
        if (navigationInsetsView != null) {
            navigationInsetsView.setOnApplyWindowInsetsListener(null);
            if (navigationInsetsView.getParent() instanceof ViewGroup) {
                ((ViewGroup) navigationInsetsView.getParent()).removeView(navigationInsetsView);
            }
            navigationInsetsView = null;
        }
        bottomButtonNavigation = null;
    }

    @Override
    public void onReset() {
        cordova.getActivity().runOnUiThread(() -> {
            for (CallbackContext callback : navigationWatchers.values()) {
                finishNavigationWatcher(callback);
            }
            navigationWatchers.clear();
            removeNavigationInsetsView();
        });
    }

    @Override
    public void onDestroy() {
        onReset();
    }

    // Mirrors the system Back behaviour at the root: send the task to the background without finishing the activity.
    private void moveToBackground(final CallbackContext callbackContext) {
        final Activity activity = cordova.getActivity();
        activity.runOnUiThread(new Runnable() {
            @Override
            public void run() {
                if (activity.moveTaskToBack(true)) {
                    callbackContext.success();
                } else {
                    callbackContext.error("Unable to move app to background");
                }
            }
        });
    }

    private void getFocusStatus(CallbackContext callbackContext) throws JSONException {
        JSONObject status = new JSONObject();
        boolean supported = Build.VERSION.SDK_INT >= Build.VERSION_CODES.M;
        status.put("supported", supported);
        status.put("authorizationStatus", "unavailable");
        status.put("isFocused", JSONObject.NULL);

        if (supported) {
            NotificationManager manager = (NotificationManager) cordova.getActivity()
                .getSystemService(Context.NOTIFICATION_SERVICE);

            if (manager != null) {
                status.put("authorizationStatus", "authorized");

                switch (manager.getCurrentInterruptionFilter()) {
                    case NotificationManager.INTERRUPTION_FILTER_ALL:
                        status.put("isFocused", false);
                        break;
                    case NotificationManager.INTERRUPTION_FILTER_PRIORITY:
                    case NotificationManager.INTERRUPTION_FILTER_ALARMS:
                    case NotificationManager.INTERRUPTION_FILTER_NONE:
                        status.put("isFocused", true);
                        break;
                    default:
                        break;
                }
            }
        }

        callbackContext.success(status);
    }

    private void logMessage(String message) {
        Log.i(TAG, message);
    }
}