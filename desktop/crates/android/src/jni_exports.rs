//! `com.blainemiller.blip.core.Native` — one JNI export per bridge function. Strings in, strings
//! out; structured state is JSON. Nothing here keeps JNI references past the call.
//!
//! jni 0.22: the JVM hands each export an `EnvUnowned`; `run` upgrades it to an `Env` inside a
//! closure and maps any JNI error to a default value (a null string / zero) instead of unwinding
//! across the FFI boundary.

use jni::errors::LogErrorAndDefault;
use jni::objects::{JClass, JString};
use jni::sys::{jboolean, jdouble, jint, JNI_FALSE, JNI_TRUE};
use jni::{Env, EnvUnowned};

use crate::bridge;

fn arg(env: &mut Env, s: &JString) -> String {
    s.try_to_string(env).unwrap_or_default()
}

fn ret<'l>(env: &mut Env<'l>, s: String) -> JString<'l> {
    env.new_string(s).unwrap_or_else(|_| JString::null())
}

fn ret_opt<'l>(env: &mut Env<'l>, s: Option<String>) -> JString<'l> {
    match s {
        Some(s) => ret(env, s),
        None => JString::null(),
    }
}

fn flag(b: bool) -> jboolean {
    if b {
        JNI_TRUE
    } else {
        JNI_FALSE
    }
}

#[no_mangle]
pub extern "system" fn Java_com_blainemiller_blip_core_Native_init<'l>(
    mut unowned: EnvUnowned<'l>,
    _: JClass<'l>,
    data_dir: JString<'l>,
    language: JString<'l>,
    model: JString<'l>,
    os: JString<'l>,
) {
    unowned
        .with_env(|env| -> jni::errors::Result<_> {
            let (d, l, m, o) = (
                arg(env, &data_dir),
                arg(env, &language),
                arg(env, &model),
                arg(env, &os),
            );
            bridge::init(&d, &l, &m, &o);
            Ok(())
        })
        .resolve::<LogErrorAndDefault>();
}

#[no_mangle]
pub extern "system" fn Java_com_blainemiller_blip_core_Native_setThermal<'l>(
    _: EnvUnowned<'l>,
    _: JClass<'l>,
    state: jint,
    temperature: jdouble,
) {
    bridge::set_thermal(state, temperature);
}

#[no_mangle]
pub extern "system" fn Java_com_blainemiller_blip_core_Native_benchStart<'l>(
    _: EnvUnowned<'l>,
    _: JClass<'l>,
    quick: jboolean,
) {
    bridge::bench_start(quick != JNI_FALSE);
}

#[no_mangle]
pub extern "system" fn Java_com_blainemiller_blip_core_Native_benchCancel<'l>(
    _: EnvUnowned<'l>,
    _: JClass<'l>,
) {
    bridge::bench_cancel();
}

#[no_mangle]
pub extern "system" fn Java_com_blainemiller_blip_core_Native_benchState<'l>(
    mut unowned: EnvUnowned<'l>,
    _: JClass<'l>,
) -> JString<'l> {
    unowned
        .with_env(|env| -> jni::errors::Result<_> {
            let s = bridge::bench_state();
            Ok(ret(env, s))
        })
        .resolve::<LogErrorAndDefault>()
}

#[no_mangle]
pub extern "system" fn Java_com_blainemiller_blip_core_Native_speedStartSelfHosted<'l>(
    mut unowned: EnvUnowned<'l>,
    _: JClass<'l>,
    base: JString<'l>,
) -> JString<'l> {
    unowned
        .with_env(|env| -> jni::errors::Result<_> {
            let b = arg(env, &base);
            let e = bridge::speed_start_self_hosted(&b);
            Ok(ret_opt(env, e))
        })
        .resolve::<LogErrorAndDefault>()
}

#[no_mangle]
pub extern "system" fn Java_com_blainemiller_blip_core_Native_speedBeginExternal<'l>(
    _: EnvUnowned<'l>,
    _: JClass<'l>,
) -> jboolean {
    flag(bridge::speed_begin_external())
}

#[no_mangle]
pub extern "system" fn Java_com_blainemiller_blip_core_Native_speedExternalProgress<'l>(
    _: EnvUnowned<'l>,
    _: JClass<'l>,
    upload: jboolean,
    mbps: jdouble,
) {
    bridge::speed_external_progress(upload != JNI_FALSE, mbps);
}

#[no_mangle]
pub extern "system" fn Java_com_blainemiller_blip_core_Native_speedExternalComplete<'l>(
    _: EnvUnowned<'l>,
    _: JClass<'l>,
    down: jdouble,
    up: jdouble,
) {
    bridge::speed_external_complete(down, up);
}

#[no_mangle]
pub extern "system" fn Java_com_blainemiller_blip_core_Native_speedExternalFail<'l>(
    mut unowned: EnvUnowned<'l>,
    _: JClass<'l>,
    message: JString<'l>,
) {
    unowned
        .with_env(|env| -> jni::errors::Result<_> {
            let m = arg(env, &message);
            bridge::speed_external_fail(&m);
            Ok(())
        })
        .resolve::<LogErrorAndDefault>();
}

#[no_mangle]
pub extern "system" fn Java_com_blainemiller_blip_core_Native_speedExternalCancelled<'l>(
    _: EnvUnowned<'l>,
    _: JClass<'l>,
) -> jboolean {
    flag(bridge::speed_external_cancelled())
}

#[no_mangle]
pub extern "system" fn Java_com_blainemiller_blip_core_Native_speedCancel<'l>(
    _: EnvUnowned<'l>,
    _: JClass<'l>,
) {
    bridge::speed_cancel();
}

#[no_mangle]
pub extern "system" fn Java_com_blainemiller_blip_core_Native_speedState<'l>(
    mut unowned: EnvUnowned<'l>,
    _: JClass<'l>,
) -> JString<'l> {
    unowned
        .with_env(|env| -> jni::errors::Result<_> {
            let s = bridge::speed_state();
            Ok(ret(env, s))
        })
        .resolve::<LogErrorAndDefault>()
}

#[no_mangle]
pub extern "system" fn Java_com_blainemiller_blip_core_Native_diskStart<'l>(
    mut unowned: EnvUnowned<'l>,
    _: JClass<'l>,
    dir: JString<'l>,
    size_mb: jint,
    label: JString<'l>,
) {
    unowned
        .with_env(|env| -> jni::errors::Result<_> {
            let (d, l) = (arg(env, &dir), arg(env, &label));
            bridge::disk_start(&d, size_mb.max(0) as u32, &l);
            Ok(())
        })
        .resolve::<LogErrorAndDefault>();
}

#[no_mangle]
pub extern "system" fn Java_com_blainemiller_blip_core_Native_diskCancel<'l>(
    _: EnvUnowned<'l>,
    _: JClass<'l>,
) {
    bridge::disk_cancel();
}

#[no_mangle]
pub extern "system" fn Java_com_blainemiller_blip_core_Native_diskState<'l>(
    mut unowned: EnvUnowned<'l>,
    _: JClass<'l>,
) -> JString<'l> {
    unowned
        .with_env(|env| -> jni::errors::Result<_> {
            let s = bridge::disk_state();
            Ok(ret(env, s))
        })
        .resolve::<LogErrorAndDefault>()
}

#[no_mangle]
pub extern "system" fn Java_com_blainemiller_blip_core_Native_ping<'l>(
    mut unowned: EnvUnowned<'l>,
    _: JClass<'l>,
    host: JString<'l>,
) -> jdouble {
    unowned
        .with_env(|env| -> jni::errors::Result<_> {
            let h = arg(env, &host);
            Ok(bridge::ping(&h))
        })
        .resolve::<LogErrorAndDefault>()
}

#[no_mangle]
pub extern "system" fn Java_com_blainemiller_blip_core_Native_traceStart<'l>(
    mut unowned: EnvUnowned<'l>,
    _: JClass<'l>,
    host: JString<'l>,
) -> JString<'l> {
    unowned
        .with_env(|env| -> jni::errors::Result<_> {
            let h = arg(env, &host);
            let e = bridge::trace_start(&h);
            Ok(ret_opt(env, e))
        })
        .resolve::<LogErrorAndDefault>()
}

#[no_mangle]
pub extern "system" fn Java_com_blainemiller_blip_core_Native_traceStop<'l>(
    _: EnvUnowned<'l>,
    _: JClass<'l>,
) {
    bridge::trace_stop();
}

#[no_mangle]
pub extern "system" fn Java_com_blainemiller_blip_core_Native_traceState<'l>(
    mut unowned: EnvUnowned<'l>,
    _: JClass<'l>,
) -> JString<'l> {
    unowned
        .with_env(|env| -> jni::errors::Result<_> {
            let s = bridge::trace_state();
            Ok(ret(env, s))
        })
        .resolve::<LogErrorAndDefault>()
}

#[no_mangle]
pub extern "system" fn Java_com_blainemiller_blip_core_Native_icmpAvailable<'l>(
    _: EnvUnowned<'l>,
    _: JClass<'l>,
) -> jboolean {
    flag(bridge::icmp_available())
}

#[no_mangle]
pub extern "system" fn Java_com_blainemiller_blip_core_Native_geoStatus<'l>(
    mut unowned: EnvUnowned<'l>,
    _: JClass<'l>,
) -> JString<'l> {
    unowned
        .with_env(|env| -> jni::errors::Result<_> {
            let s = bridge::geo_status();
            Ok(ret(env, s))
        })
        .resolve::<LogErrorAndDefault>()
}

#[no_mangle]
pub extern "system" fn Java_com_blainemiller_blip_core_Native_geoDownload<'l>(
    _: EnvUnowned<'l>,
    _: JClass<'l>,
) {
    bridge::geo_download();
}

#[no_mangle]
pub extern "system" fn Java_com_blainemiller_blip_core_Native_geoRemove<'l>(
    _: EnvUnowned<'l>,
    _: JClass<'l>,
) {
    bridge::geo_remove();
}

#[no_mangle]
pub extern "system" fn Java_com_blainemiller_blip_core_Native_wanIp<'l>(
    mut unowned: EnvUnowned<'l>,
    _: JClass<'l>,
) -> JString<'l> {
    unowned
        .with_env(|env| -> jni::errors::Result<_> {
            let ip = bridge::wan_ip();
            Ok(ret_opt(env, ip))
        })
        .resolve::<LogErrorAndDefault>()
}

#[no_mangle]
pub extern "system" fn Java_com_blainemiller_blip_core_Native_translate<'l>(
    mut unowned: EnvUnowned<'l>,
    _: JClass<'l>,
    key: JString<'l>,
) -> JString<'l> {
    unowned
        .with_env(|env| -> jni::errors::Result<_> {
            let k = arg(env, &key);
            let s = bridge::translate(&k);
            Ok(ret(env, s))
        })
        .resolve::<LogErrorAndDefault>()
}

#[no_mangle]
pub extern "system" fn Java_com_blainemiller_blip_core_Native_lineTest<'l>(
    mut unowned: EnvUnowned<'l>,
    _: JClass<'l>,
    input: JString<'l>,
) -> JString<'l> {
    unowned
        .with_env(|env| -> jni::errors::Result<_> {
            let i = arg(env, &input);
            let out = bridge::line_test(&i);
            Ok(ret(env, out))
        })
        .resolve::<LogErrorAndDefault>()
}

#[no_mangle]
pub extern "system" fn Java_com_blainemiller_blip_core_Native_lineTestCancel<'l>(
    _: EnvUnowned<'l>,
    _: JClass<'l>,
) {
    bridge::line_test_cancel();
}

#[no_mangle]
pub extern "system" fn Java_com_blainemiller_blip_core_Native_lineStart<'l>(
    mut unowned: EnvUnowned<'l>,
    _: JClass<'l>,
    input: JString<'l>,
) -> JString<'l> {
    unowned
        .with_env(|env| -> jni::errors::Result<_> {
            let i = arg(env, &input);
            Ok(ret_opt(env, bridge::line_start(&i)))
        })
        .resolve::<LogErrorAndDefault>()
}

#[no_mangle]
pub extern "system" fn Java_com_blainemiller_blip_core_Native_lineState<'l>(
    mut unowned: EnvUnowned<'l>,
    _: JClass<'l>,
) -> JString<'l> {
    unowned
        .with_env(|env| -> jni::errors::Result<_> {
            let out = bridge::line_state();
            Ok(ret(env, out))
        })
        .resolve::<LogErrorAndDefault>()
}
