package com.fqapp.fqapp

import android.content.Context
import android.view.View
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.lang.reflect.Method
import java.lang.reflect.Modifier

// Note: 多厂商墨水屏整屏全刷（压残影）。纯反射探测各厂商私有 EPD 接口（零私有 JAR），
// 探测与调用均以 runCatching 兜底，不支持的设备静默降级为 generic。
// 通道 fqapp/eink-refresh：isSupported / refresh / vendor。
class EinkRefreshPlugin : FlutterPlugin, ActivityAware, MethodChannel.MethodCallHandler {
    private var appContext: Context? = null
    private var activityBinding: ActivityPluginBinding? = null
    private var methods: MethodChannel? = null
    private val driver = EpdRefreshDriver()

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        appContext = binding.applicationContext
        methods = MethodChannel(binding.binaryMessenger, "fqapp/eink-refresh").also {
            it.setMethodCallHandler(this)
        }
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        methods?.setMethodCallHandler(null)
        methods = null
        activityBinding = null
        appContext = null
        driver.reset()
    }

    override fun onAttachedToActivity(binding: ActivityPluginBinding) {
        activityBinding = binding
    }

    override fun onDetachedFromActivityForConfigChanges() {
        activityBinding = null
    }

    override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) {
        activityBinding = binding
    }

    override fun onDetachedFromActivity() {
        activityBinding = null
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "isSupported" -> result.success(driver.isSupported())
            "refresh" -> {
                val context = appContext
                val decorView = runCatching {
                    activityBinding?.activity?.window?.decorView
                }.getOrNull()
                result.success(if (context != null) driver.refresh(context, decorView) else false)
            }
            "vendor" -> result.success(driver.vendor())
            else -> result.notImplemented()
        }
    }
}

internal interface EpdAdapter {
    val vendor: String
    fun refresh(context: Context, decorView: View?): Boolean
}

internal class EpdRefreshDriver(
    private val classLoader: (String) -> Class<*>? = { name ->
        runCatching { Class.forName(name) }.getOrNull()
    },
) {
    private var resolved = false
    private var adapter: EpdAdapter? = null

    fun isSupported(): Boolean = resolveAdapter() != null

    fun vendor(): String = resolveAdapter()?.vendor ?: VENDOR_GENERIC

    fun refresh(context: Context, decorView: View?): Boolean {
        val current = resolveAdapter() ?: return false
        return runCatching { current.refresh(context, decorView) }.getOrDefault(false)
    }

    fun reset() {
        resolved = false
        adapter = null
    }

    private fun resolveAdapter(): EpdAdapter? {
        if (resolved) return adapter
        adapter = resolveHisense()
            ?: resolveOnyx()
            ?: resolveBigme()
            ?: resolveMeebook()
        resolved = true
        return adapter
    }

    private fun resolveHisense(): EpdAdapter? = runCatching {
        val clazz = classLoader("com.hmct.epd.EpdManager") ?: return@runCatching null
        val forceClear = clazz.getMethod("forceClear")
        HisenseEpdAdapter(forceClear)
    }.getOrNull()

    private fun resolveOnyx(): EpdAdapter? = runCatching {
        val clazz = classLoader("android.onyx.hardware.device.EpdController") ?: return@runCatching null
        val applyGCOnce = runCatching { clazz.getMethod("applyGCOnce") }.getOrNull()
        val invalidateCall = findViewModeMethod(clazz, "invalidate")
        if (applyGCOnce == null && invalidateCall == null) return@runCatching null
        OnyxEpdAdapter(
            applyGCOnce = applyGCOnce,
            invalidate = invalidateCall?.first,
            gcMode = invalidateCall?.second,
        )
    }.getOrNull()

    private fun resolveBigme(): EpdAdapter? = runCatching {
        val clazz = classLoader("com.xrz.epd.EpdManager") ?: return@runCatching null
        resolveReflectiveAdapter(clazz, VENDOR_BIGME, systemServiceName = "epd")
    }.getOrNull()

    private fun resolveMeebook(): EpdAdapter? = runCatching {
        val clazz = classLoader("com.boyue.epd.EpdController")
            ?: classLoader("android.widget.EpdController")
            ?: return@runCatching null
        resolveReflectiveAdapter(clazz, VENDOR_MEEBOOK, systemServiceName = "epd")
    }.getOrNull()

    private fun resolveReflectiveAdapter(
        clazz: Class<*>,
        vendor: String,
        systemServiceName: String?,
    ): EpdAdapter? {
        val getInstanceNoArg = runCatching { clazz.getMethod("getInstance") }
            .getOrNull()
            ?.takeIf { Modifier.isStatic(it.modifiers) }
        val getInstanceWithContext = runCatching { clazz.getMethod("getInstance", Context::class.java) }
            .getOrNull()
            ?.takeIf { Modifier.isStatic(it.modifiers) }
        val hasReceiverSource = getInstanceNoArg != null ||
            getInstanceWithContext != null ||
            systemServiceName != null

        for (name in GENERIC_FULL_REFRESH_METHODS) {
            val noArg = runCatching { clazz.getMethod(name) }.getOrNull()
            if (noArg != null && (Modifier.isStatic(noArg.modifiers) || hasReceiverSource)) {
                return ReflectiveEpdAdapter(
                    vendor = vendor,
                    method = noArg,
                    argKind = ReflectiveEpdAdapter.ArgKind.NONE,
                    modeArg = null,
                    getInstanceNoArg = getInstanceNoArg,
                    getInstanceWithContext = getInstanceWithContext,
                    systemServiceName = systemServiceName,
                )
            }
            val viewMode = findViewModeMethod(clazz, name)
            if (viewMode != null && (Modifier.isStatic(viewMode.first.modifiers) || hasReceiverSource)) {
                return ReflectiveEpdAdapter(
                    vendor = vendor,
                    method = viewMode.first,
                    argKind = ReflectiveEpdAdapter.ArgKind.VIEW_AND_MODE,
                    modeArg = viewMode.second,
                    getInstanceNoArg = getInstanceNoArg,
                    getInstanceWithContext = getInstanceWithContext,
                    systemServiceName = systemServiceName,
                )
            }
            val viewArg = runCatching { clazz.getMethod(name, View::class.java) }.getOrNull()
            if (viewArg != null && (Modifier.isStatic(viewArg.modifiers) || hasReceiverSource)) {
                return ReflectiveEpdAdapter(
                    vendor = vendor,
                    method = viewArg,
                    argKind = ReflectiveEpdAdapter.ArgKind.VIEW,
                    modeArg = null,
                    getInstanceNoArg = getInstanceNoArg,
                    getInstanceWithContext = getInstanceWithContext,
                    systemServiceName = systemServiceName,
                )
            }
            val contextArg = runCatching { clazz.getMethod(name, Context::class.java) }.getOrNull()
            if (contextArg != null && (Modifier.isStatic(contextArg.modifiers) || hasReceiverSource)) {
                return ReflectiveEpdAdapter(
                    vendor = vendor,
                    method = contextArg,
                    argKind = ReflectiveEpdAdapter.ArgKind.CONTEXT,
                    modeArg = null,
                    getInstanceNoArg = getInstanceNoArg,
                    getInstanceWithContext = getInstanceWithContext,
                    systemServiceName = systemServiceName,
                )
            }
        }
        return null
    }

    private fun findViewModeMethod(clazz: Class<*>, name: String): Pair<Method, Any>? {
        for (method in clazz.methods) {
            if (method.name != name) continue
            val params = method.parameterTypes
            if (params.size != 2 || !View::class.java.isAssignableFrom(params[0])) continue
            val gcMode = resolveGcMode(params[1]) ?: continue
            return method to gcMode
        }
        return null
    }

    private fun resolveGcMode(modeType: Class<*>): Any? {
        val enumConstants = modeType.enumConstants
        if (enumConstants != null) {
            for (candidate in GC_MODE_NAMES) {
                enumConstants.firstOrNull { (it as? Enum<*>)?.name == candidate }?.let { return it }
            }
        }
        for (candidate in GC_MODE_NAMES) {
            val fieldValue = runCatching { modeType.getField(candidate).get(null) }.getOrNull()
            if (fieldValue != null) return fieldValue
        }
        return null
    }

    companion object {
        const val VENDOR_HISENSE = "hisense"
        const val VENDOR_ONYX = "onyx"
        const val VENDOR_BIGME = "bigme"
        const val VENDOR_MEEBOOK = "meebook"
        const val VENDOR_GENERIC = "generic"

        private val GC_MODE_NAMES = listOf("GC", "GC16", "FULL", "EPD_FULL")
        private val GENERIC_FULL_REFRESH_METHODS = listOf(
            "forceClear",
            "fullRefresh",
            "epdFullRefresh",
            "refreshScreen",
            "applyGCOnce",
            "invalidate",
            "refresh",
        )
    }
}

private class HisenseEpdAdapter(
    private val forceClear: Method,
) : EpdAdapter {
    override val vendor: String = EpdRefreshDriver.VENDOR_HISENSE

    override fun refresh(context: Context, decorView: View?): Boolean = runCatching {
        if (Modifier.isStatic(forceClear.modifiers)) {
            forceClear.invoke(null)
            true
        } else {
            val service = context.getSystemService("epd") ?: return@runCatching false
            forceClear.invoke(service)
            true
        }
    }.getOrDefault(false)
}

private class OnyxEpdAdapter(
    private val applyGCOnce: Method?,
    private val invalidate: Method?,
    private val gcMode: Any?,
) : EpdAdapter {
    override val vendor: String = EpdRefreshDriver.VENDOR_ONYX

    override fun refresh(context: Context, decorView: View?): Boolean {
        val gcOnce = applyGCOnce
        if (gcOnce != null) {
            val applied = runCatching {
                gcOnce.invoke(null)
                true
            }.getOrDefault(false)
            if (applied) return true
        }
        val invalidateMethod = invalidate
        val mode = gcMode
        if (invalidateMethod != null && mode != null && decorView != null) {
            return runCatching {
                invalidateMethod.invoke(null, decorView, mode)
                true
            }.getOrDefault(false)
        }
        return false
    }
}

private class ReflectiveEpdAdapter(
    override val vendor: String,
    private val method: Method,
    private val argKind: ArgKind,
    private val modeArg: Any?,
    private val getInstanceNoArg: Method?,
    private val getInstanceWithContext: Method?,
    private val systemServiceName: String?,
) : EpdAdapter {
    enum class ArgKind {
        NONE,
        VIEW,
        CONTEXT,
        VIEW_AND_MODE,
    }

    override fun refresh(context: Context, decorView: View?): Boolean = runCatching {
        val receiver = if (Modifier.isStatic(method.modifiers)) {
            null
        } else {
            resolveReceiver(context) ?: return@runCatching false
        }
        when (argKind) {
            ArgKind.NONE -> {
                method.invoke(receiver)
                true
            }
            ArgKind.VIEW -> {
                val view = decorView ?: return@runCatching false
                method.invoke(receiver, view)
                true
            }
            ArgKind.CONTEXT -> {
                method.invoke(receiver, context)
                true
            }
            ArgKind.VIEW_AND_MODE -> {
                val view = decorView ?: return@runCatching false
                val mode = modeArg ?: return@runCatching false
                method.invoke(receiver, view, mode)
                true
            }
        }
    }.getOrDefault(false)

    private fun resolveReceiver(context: Context): Any? =
        runCatching { getInstanceWithContext?.invoke(null, context) }.getOrNull()
            ?: runCatching { getInstanceNoArg?.invoke(null) }.getOrNull()
            ?: systemServiceName?.let { name ->
                runCatching { context.getSystemService(name) }.getOrNull()
            }
}
