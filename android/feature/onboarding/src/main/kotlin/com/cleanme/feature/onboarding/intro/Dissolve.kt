package com.cleanme.feature.onboarding.intro

import android.graphics.RuntimeShader
import android.os.Build
import androidx.annotation.RequiresApi
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.RenderEffect
import androidx.compose.ui.graphics.asComposeRenderEffect
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.layout.layout
import kotlin.math.floor

/** Crumbles a layer into sand behind a front moving down. Needs Android 13's shaders. */
@RequiresApi(Build.VERSION_CODES.TIRAMISU)
internal class Dissolve(private val edgeA: Color, private val edgeB: Color) {
    private val shader = RuntimeShader(SOURCE)

    fun effect(front: Float, density: Float): RenderEffect {
        shader.setFloatUniform("front", front / density)
        shader.setFloatUniform("density", density)
        shader.setFloatUniform("band", CleanseScript.BAND)
        shader.setColorUniform("edgeA", edgeA.toArgb())
        shader.setColorUniform("edgeB", edgeB.toArgb())
        return android.graphics.RenderEffect.createRuntimeShaderEffect(shader, "content").asComposeRenderEffect()
    }

    private companion object {
        const val SOURCE = """
            uniform shader content;
            uniform float front;
            uniform float density;
            uniform float band;
            layout(color) uniform half4 edgeA;
            layout(color) uniform half4 edgeB;

            float hash(float2 p) {
                p = fract(p * float2(123.34, 456.21));
                p += dot(p, p + 45.32);
                return fract(p.x * p.y);
            }
            float noise(float2 p) {
                float2 i = floor(p);
                float2 f = fract(p);
                float2 u = f * f * (3.0 - 2.0 * f);
                return mix(mix(hash(i), hash(i + float2(1, 0)), u.x), mix(hash(i + float2(0, 1)), hash(i + float2(1, 1)), u.x), u.y);
            }
            float fbm(float2 p) {
                float value = 0.0;
                float amplitude = 0.5;
                for (int i = 0; i < 4; i++) {
                    value += amplitude * noise(p);
                    p *= 2.03;
                    amplitude *= 0.5;
                }
                return value;
            }
            half4 main(float2 at) {
                half4 color = content.eval(at);
                if (color.a < 0.002) return color;
                float2 position = at / density;
                // A ragged front: large soft noise, so the edge eats into the photos unevenly.
                float n = fbm(position * 0.032);
                float e = (front - position.y) / band + (n - 0.5) * 1.6;
                if (e <= 0.0) return color;
                // Each grain blows away at its own moment.
                float death = 0.3 + 0.7 * hash(floor(position / 2.4));
                if (e >= death) return half4(0.0);
                float heat = smoothstep(0.0, death, e);
                float ember = smoothstep(death - 0.24, death, e);
                half3 rgb = color.rgb / max(color.a, 0.001);
                rgb = mix(rgb, mix(edgeA.rgb, edgeB.rgb, half(n)), half(max(heat * 0.7, ember)));
                half alpha = color.a * half(1.0 - ember * 0.25);
                return half4(min(rgb, half3(1.0)) * alpha, alpha);
            }
        """
    }
}

@Composable
internal fun rememberDissolve(edgeA: Color, edgeB: Color): Dissolve? =
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) remember(edgeA, edgeB) { Dissolve(edgeA, edgeB) } else null
