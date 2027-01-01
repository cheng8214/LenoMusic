package com.lenomusic.android.ui.theme

import android.app.Activity
import android.os.Build
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Shapes
import androidx.compose.material3.Typography
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.dynamicDarkColorScheme
import androidx.compose.material3.dynamicLightColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.SideEffect
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.core.view.WindowCompat
import com.lenomusic.android.model.AppSettings
import com.lenomusic.android.model.ThemeMode

/*
 * LenoMusic visual language: warm, quiet, editorial.
 * Dynamic color is the primary source of brand color on Android 12+;
 * the "Atelier" schemes below are the hand-tuned fallback (espresso ink, ivory paper, soft copper).
 */
private val AtelierDarkColorScheme = darkColorScheme(
    primary = Color(0xFFE9C69E),
    onPrimary = Color(0xFF442B10),
    primaryContainer = Color(0xFF5C3F22),
    onPrimaryContainer = Color(0xFFFFE0BF),
    inversePrimary = Color(0xFF7A5A3A),
    secondary = Color(0xFFD7C4B0),
    onSecondary = Color(0xFF3B2E21),
    secondaryContainer = Color(0xFF4A3A2C),
    onSecondaryContainer = Color(0xFFF3E0CE),
    tertiary = Color(0xFFB9CBB3),
    onTertiary = Color(0xFF253423),
    tertiaryContainer = Color(0xFF3B4B37),
    onTertiaryContainer = Color(0xFFD5E8CE),
    background = Color(0xFF131210),
    onBackground = Color(0xFFEDE6DD),
    surface = Color(0xFF131210),
    onSurface = Color(0xFFEDE6DD),
    surfaceVariant = Color(0xFF4D453C),
    onSurfaceVariant = Color(0xFFD2C6B8),
    surfaceTint = Color(0xFFE9C69E),
    inverseSurface = Color(0xFFE9E1D8),
    inverseOnSurface = Color(0xFF322F2B),
    error = Color(0xFFFFB4AB),
    onError = Color(0xFF690005),
    errorContainer = Color(0xFF93000A),
    onErrorContainer = Color(0xFFFFDAD6),
    outline = Color(0xFF998E81),
    outlineVariant = Color(0xFF4C443A),
    scrim = Color.Black,
    surfaceBright = Color(0xFF393531),
    surfaceDim = Color(0xFF131210),
    surfaceContainerLowest = Color(0xFF0D0C0B),
    surfaceContainerLow = Color(0xFF1B1A17),
    surfaceContainer = Color(0xFF201E1B),
    surfaceContainerHigh = Color(0xFF2A2824),
    surfaceContainerHighest = Color(0xFF35322D)
)

private val AtelierLightColorScheme = lightColorScheme(
    primary = Color(0xFF795935),
    onPrimary = Color(0xFFFFFFFF),
    primaryContainer = Color(0xFFF6DDBF),
    onPrimaryContainer = Color(0xFF2B1904),
    inversePrimary = Color(0xFFE9C69E),
    secondary = Color(0xFF68594A),
    onSecondary = Color(0xFFFFFFFF),
    secondaryContainer = Color(0xFFF0E1D2),
    onSecondaryContainer = Color(0xFF261A0F),
    tertiary = Color(0xFF4B6147),
    onTertiary = Color(0xFFFFFFFF),
    tertiaryContainer = Color(0xFFD2E8CC),
    onTertiaryContainer = Color(0xFF0B200B),
    background = Color(0xFFFAF7F2),
    onBackground = Color(0xFF1C1B18),
    surface = Color(0xFFFAF7F2),
    onSurface = Color(0xFF1C1B18),
    surfaceVariant = Color(0xFFECE2D6),
    onSurfaceVariant = Color(0xFF4F463C),
    surfaceTint = Color(0xFF795935),
    inverseSurface = Color(0xFF32302C),
    inverseOnSurface = Color(0xFFF5EFE8),
    error = Color(0xFFBA1A1A),
    onError = Color(0xFFFFFFFF),
    errorContainer = Color(0xFFFFDAD6),
    onErrorContainer = Color(0xFF410002),
    outline = Color(0xFF81766A),
    outlineVariant = Color(0xFFD3C6B7),
    scrim = Color.Black,
    surfaceBright = Color(0xFFFAF7F2),
    surfaceDim = Color(0xFFDDD6CE),
    surfaceContainerLowest = Color(0xFFFFFFFF),
    surfaceContainerLow = Color(0xFFF6F1EA),
    surfaceContainer = Color(0xFFF0EAE1),
    surfaceContainerHigh = Color(0xFFEAE3DA),
    surfaceContainerHighest = Color(0xFFE3DCD2)
)

/*
 * Type pairing: an editorial serif reserved for the wordmark / display moments,
 * and a neutral sans for everything the listener actually operates.
 */
private val LenoTypography = Typography(
    displayLarge = TextStyle(
        fontFamily = FontFamily.Serif,
        fontWeight = FontWeight.Normal,
        fontSize = 52.sp,
        lineHeight = 58.sp,
        letterSpacing = (-0.5).sp
    ),
    displayMedium = TextStyle(
        fontFamily = FontFamily.Serif,
        fontWeight = FontWeight.Normal,
        fontSize = 44.sp,
        lineHeight = 52.sp,
        letterSpacing = (-0.4).sp
    ),
    displaySmall = TextStyle(
        fontFamily = FontFamily.Serif,
        fontWeight = FontWeight.Medium,
        fontSize = 34.sp,
        lineHeight = 42.sp,
        letterSpacing = (-0.4).sp
    ),
    headlineLarge = TextStyle(
        fontFamily = FontFamily.SansSerif,
        fontWeight = FontWeight.Bold,
        fontSize = 28.sp,
        lineHeight = 36.sp,
        letterSpacing = (-0.4).sp
    ),
    headlineMedium = TextStyle(
        fontFamily = FontFamily.SansSerif,
        fontWeight = FontWeight.SemiBold,
        fontSize = 24.sp,
        lineHeight = 32.sp,
        letterSpacing = (-0.3).sp
    ),
    headlineSmall = TextStyle(
        fontFamily = FontFamily.SansSerif,
        fontWeight = FontWeight.SemiBold,
        fontSize = 21.sp,
        lineHeight = 28.sp,
        letterSpacing = (-0.2).sp
    ),
    titleLarge = TextStyle(
        fontFamily = FontFamily.SansSerif,
        fontWeight = FontWeight.SemiBold,
        fontSize = 19.sp,
        lineHeight = 26.sp,
        letterSpacing = (-0.1).sp
    ),
    titleMedium = TextStyle(
        fontFamily = FontFamily.SansSerif,
        fontWeight = FontWeight.Medium,
        fontSize = 16.sp,
        lineHeight = 24.sp,
        letterSpacing = 0.sp
    ),
    titleSmall = TextStyle(
        fontFamily = FontFamily.SansSerif,
        fontWeight = FontWeight.Medium,
        fontSize = 14.sp,
        lineHeight = 20.sp,
        letterSpacing = 0.05.sp
    ),
    bodyLarge = TextStyle(
        fontFamily = FontFamily.SansSerif,
        fontWeight = FontWeight.Normal,
        fontSize = 16.sp,
        lineHeight = 24.sp,
        letterSpacing = 0.1.sp
    ),
    bodyMedium = TextStyle(
        fontFamily = FontFamily.SansSerif,
        fontWeight = FontWeight.Normal,
        fontSize = 14.sp,
        lineHeight = 21.sp,
        letterSpacing = 0.1.sp
    ),
    bodySmall = TextStyle(
        fontFamily = FontFamily.SansSerif,
        fontWeight = FontWeight.Normal,
        fontSize = 12.sp,
        lineHeight = 18.sp,
        letterSpacing = 0.2.sp
    ),
    labelLarge = TextStyle(
        fontFamily = FontFamily.SansSerif,
        fontWeight = FontWeight.Medium,
        fontSize = 14.sp,
        lineHeight = 20.sp,
        letterSpacing = 0.1.sp
    ),
    labelMedium = TextStyle(
        fontFamily = FontFamily.SansSerif,
        fontWeight = FontWeight.Medium,
        fontSize = 12.sp,
        lineHeight = 16.sp,
        letterSpacing = 0.3.sp
    ),
    labelSmall = TextStyle(
        fontFamily = FontFamily.SansSerif,
        fontWeight = FontWeight.Medium,
        fontSize = 11.sp,
        lineHeight = 16.sp,
        letterSpacing = 0.4.sp
    )
)

private val LenoShapes = Shapes(
    extraSmall = RoundedCornerShape(6.dp),
    small = RoundedCornerShape(10.dp),
    medium = RoundedCornerShape(14.dp),
    large = RoundedCornerShape(20.dp),
    extraLarge = RoundedCornerShape(28.dp)
)

@Composable
fun LenoMusicTheme(
    settings: AppSettings,
    content: @Composable () -> Unit
) {
    val context = LocalContext.current
    val darkTheme = when (settings.themeMode) {
        ThemeMode.SYSTEM -> isSystemInDarkTheme()
        ThemeMode.DARK -> true
        ThemeMode.LIGHT -> false
    }

    val baseScheme = when {
        settings.dynamicColor && Build.VERSION.SDK_INT >= Build.VERSION_CODES.S -> {
            if (darkTheme) dynamicDarkColorScheme(context) else dynamicLightColorScheme(context)
        }
        darkTheme -> AtelierDarkColorScheme
        else -> AtelierLightColorScheme
    }

    // OLED mode keeps the canvas true black and steps the tonal containers down one level,
    // so elevation still reads as hierarchy without lifting the background off pure black.
    val colorScheme = if (darkTheme && settings.oledPureBlack) {
        baseScheme.copy(
            background = Color.Black,
            surface = Color.Black,
            surfaceDim = Color.Black,
            surfaceContainerLowest = Color.Black,
            surfaceContainerLow = baseScheme.surfaceContainerLowest,
            surfaceContainer = baseScheme.surfaceContainerLow,
            surfaceContainerHigh = baseScheme.surfaceContainer,
            surfaceContainerHighest = baseScheme.surfaceContainerHigh
        )
    } else {
        baseScheme
    }

    val view = LocalView.current
    if (!view.isInEditMode) {
        SideEffect {
            val activity = view.context as? Activity
            if (activity != null) {
                val controller = WindowCompat.getInsetsController(activity.window, view)
                controller.isAppearanceLightStatusBars = !darkTheme
                controller.isAppearanceLightNavigationBars = !darkTheme
            }
        }
    }

    val currentDensity = LocalDensity.current
    val scaledDensity = Density(
        density = currentDensity.density,
        fontScale = currentDensity.fontScale * settings.fontScaleTier.scale
    )

    CompositionLocalProvider(LocalDensity provides scaledDensity) {
        MaterialTheme(
            colorScheme = colorScheme,
            typography = LenoTypography,
            shapes = LenoShapes,
            content = content
        )
    }
}
