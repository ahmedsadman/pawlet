package com.pastabyte.pawlet

import android.app.Activity
import android.app.AppOpsManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Process
import android.provider.Settings
import java.lang.reflect.Method

/**
 * MIUI/HyperOS-only settings that can keep bank SMS from reaching Pawlet even
 * with the SMS permission granted.
 *
 * The op codes and activity names are undocumented MIUI internals (the same ones
 * Telegram relies on), so every call degrades to "unknown" / App info rather
 * than throwing.
 */
object XiaomiSetup {
    /** MIUI `OP_READ_NOTIFICATION_SMS`: bank and service SMS. */
    const val OP_NOTIFICATION_SMS = 10018

    /** MIUI `OP_AUTO_START`: being started by a broadcast while closed. */
    const val OP_AUTOSTART = 10008

    private const val SECURITY_CENTER = "com.miui.securitycenter"

    /**
     * A Xiaomi-made phone running MIUI or HyperOS. Both halves matter: Xiaomi
     * Android One phones run stock Android, and MIUI ports exist on other
     * hardware.
     */
    fun isXiaomi(): Boolean = xiaomi

    // Fixed for the life of the process, so read once.
    private val xiaomi: Boolean by lazy {
        try {
            Build.MANUFACTURER.equals("Xiaomi", ignoreCase = true) &&
                (systemProperty("ro.miui.ui.version.name").isNotEmpty() ||
                    systemProperty("ro.mi.os.version.name").isNotEmpty())
        } catch (_: Throwable) {
            false
        }
    }

    // Null when the hidden API is missing or blocked; looked up once.
    private val checkOpNoThrow: Method? by lazy {
        try {
            AppOpsManager::class.java.getMethod(
                "checkOpNoThrow",
                Int::class.javaPrimitiveType,
                Int::class.javaPrimitiveType,
                String::class.java,
            )
        } catch (_: Throwable) {
            null
        }
    }

    /**
     * True when [op] is allowed, false when it is denied (MODE_IGNORED), and
     * null for anything else: an unknown mode, a blocked reflective call, or a
     * phone that isn't Xiaomi. Null never makes Pawlet nag.
     */
    fun checkOp(context: Context, op: Int): Boolean? {
        if (!xiaomi) return null
        val method = checkOpNoThrow ?: return null
        return try {
            val appOps = context.getSystemService(Context.APP_OPS_SERVICE) as AppOpsManager
            when (method.invoke(appOps, op, Process.myUid(), context.packageName) as Int) {
                AppOpsManager.MODE_ALLOWED -> true
                AppOpsManager.MODE_IGNORED -> false
                else -> null
            }
        } catch (_: Throwable) {
            null
        }
    }

    /**
     * Opens the Xiaomi screen for [row] ("notificationSms", "autostart",
     * "batterySaver"), trying each known target, then Pawlet's App info page.
     * Returns true when some screen started.
     */
    fun open(activity: Activity, row: String): Boolean {
        val targets = when (row) {
            "notificationSms" -> permissionEditors(activity)
            "autostart" -> listOf(
                Intent().setComponent(
                    ComponentName(
                        SECURITY_CENTER,
                        "com.miui.permcenter.autostart.AutoStartManagementActivity",
                    ),
                ),
            ) + permissionEditors(activity)
            "batterySaver" -> listOf(
                Intent()
                    .setComponent(
                        ComponentName(
                            "com.miui.powerkeeper",
                            "com.miui.powerkeeper.ui.HiddenAppsConfigActivity",
                        ),
                    )
                    .putExtra("package_name", activity.packageName)
                    .putExtra(
                        "package_label",
                        activity.applicationInfo.loadLabel(activity.packageManager).toString(),
                    ),
            )
            else -> emptyList()
        } + Intent(
            Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
            Uri.fromParts("package", activity.packageName, null),
        )
        for (intent in targets) {
            try {
                activity.startActivity(intent)
                return true
            } catch (_: Exception) {
                // Missing on this MIUI build, or not exported: try the next.
            }
        }
        return false
    }

    private fun permissionEditors(context: Context): List<Intent> = listOf(
        "com.miui.permcenter.permissions.PermissionsEditorActivity",
        "com.miui.permcenter.permissions.AppPermissionsEditorActivity",
    ).map { activityName ->
        Intent("miui.intent.action.APP_PERM_EDITOR")
            .setComponent(ComponentName(SECURITY_CENTER, activityName))
            .putExtra("extra_pkgname", context.packageName)
            .putExtra("extra_package_uid", Process.myUid())
    }

    private fun systemProperty(key: String): String {
        val get = Class.forName("android.os.SystemProperties")
            .getMethod("get", String::class.java)
        return (get.invoke(null, key) as? String).orEmpty()
    }
}
