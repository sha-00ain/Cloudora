package com.cloudora.lite

// Generated from rust/core/src/theme.rs so both clients share one palette.
// Contrast of every pair is checked by the Rust unit tests.

class AppTheme(
    val id: String, val name: String, val dark: Boolean,
    val bg: Int, val chatBg: Int, val headerBg: Int, val text: Int, val subtle: Int,
    val accent: Int, val accentText: Int, val selBg: Int, val selText: Int, val hover: Int,
    val bubbleIn: Int, val bubbleInText: Int, val bubbleOut: Int, val bubbleOutText: Int,
    val divider: Int, val inputBg: Int, val badgeMuted: Int, val danger: Int,
)

object Themes {
    val all: List<AppTheme> = listOf(
        AppTheme("day", "Telegram Day", false, 0xFFFFFFFF.toInt(), 0xFFDFE7EE.toInt(), 0xFFFFFFFF.toInt(), 0xFF000000.toInt(), 0xFF5F6F7F.toInt(), 0xFF2B7BB9.toInt(), 0xFFFFFFFF.toInt(), 0xFF2B7BB9.toInt(), 0xFFFFFFFF.toInt(), 0xFFF1F3F5.toInt(), 0xFFFFFFFF.toInt(), 0xFF000000.toInt(), 0xFFEEFFDE.toInt(), 0xFF000000.toInt(), 0xFFE1E5E9.toInt(), 0xFFFFFFFF.toInt(), 0xFF6F7F8E.toInt(), 0xFFC62828.toInt()),
        AppTheme("night", "Telegram Night", true, 0xFF17212B.toInt(), 0xFF0E1621.toInt(), 0xFF17212B.toInt(), 0xFFF5F5F5.toInt(), 0xFF8FA1B2.toInt(), 0xFF6AB3F3.toInt(), 0xFF0E1621.toInt(), 0xFF2B5278.toInt(), 0xFFFFFFFF.toInt(), 0xFF202B36.toInt(), 0xFF182533.toInt(), 0xFFF5F5F5.toInt(), 0xFF2B5278.toInt(), 0xFFFFFFFF.toInt(), 0xFF0E1621.toInt(), 0xFF17212B.toInt(), 0xFF5B6B7B.toInt(), 0xFFFF7A7A.toInt()),
        AppTheme("aurora", "Aurora", true, 0xFF1B1730.toInt(), 0xFF120F23.toInt(), 0xFF1B1730.toInt(), 0xFFF1EDFF.toInt(), 0xFFA59FC7.toInt(), 0xFF9B7BFF.toInt(), 0xFF120F23.toInt(), 0xFF4A3A8F.toInt(), 0xFFFFFFFF.toInt(), 0xFF251F42.toInt(), 0xFF241F3F.toInt(), 0xFFF1EDFF.toInt(), 0xFF5A46B5.toInt(), 0xFFFFFFFF.toInt(), 0xFF2F2858.toInt(), 0xFF1B1730.toInt(), 0xFF6D6590.toInt(), 0xFFFF8A9B.toInt()),
        AppTheme("ocean", "Ocean", false, 0xFFF7FCFD.toInt(), 0xFFD5ECF0.toInt(), 0xFFF7FCFD.toInt(), 0xFF0B2A33.toInt(), 0xFF4F7480.toInt(), 0xFF00798C.toInt(), 0xFFFFFFFF.toInt(), 0xFF00798C.toInt(), 0xFFFFFFFF.toInt(), 0xFFE6F3F6.toInt(), 0xFFFFFFFF.toInt(), 0xFF0B2A33.toInt(), 0xFFB8E6EE.toInt(), 0xFF072028.toInt(), 0xFFD3E6EA.toInt(), 0xFFFFFFFF.toInt(), 0xFF5D8591.toInt(), 0xFFB3261E.toInt()),
        AppTheme("forest", "Forest", true, 0xFF15221B.toInt(), 0xFF0D1812.toInt(), 0xFF15221B.toInt(), 0xFFE9F5EC.toInt(), 0xFF8FAE9A.toInt(), 0xFF5FCF8A.toInt(), 0xFF0D1812.toInt(), 0xFF2C6B46.toInt(), 0xFFFFFFFF.toInt(), 0xFF1C2E24.toInt(), 0xFF1B2D23.toInt(), 0xFFE9F5EC.toInt(), 0xFF245A3A.toInt(), 0xFFFFFFFF.toInt(), 0xFF24382D.toInt(), 0xFF15221B.toInt(), 0xFF58745F.toInt(), 0xFFFF8A80.toInt()),
        AppTheme("sunset", "Sunset", false, 0xFFFFFAF5.toInt(), 0xFFF6E3D3.toInt(), 0xFFFFFAF5.toInt(), 0xFF2B1810.toInt(), 0xFF86624F.toInt(), 0xFFB4430C.toInt(), 0xFFFFFFFF.toInt(), 0xFFB4430C.toInt(), 0xFFFFFFFF.toInt(), 0xFFFBEEE3.toInt(), 0xFFFFFFFF.toInt(), 0xFF2B1810.toInt(), 0xFFFFD9BD.toInt(), 0xFF2B1810.toInt(), 0xFFF0DCCB.toInt(), 0xFFFFFFFF.toInt(), 0xFF96755F.toInt(), 0xFFB3261E.toInt()),
        AppTheme("graphite", "Graphite", true, 0xFF000000.toInt(), 0xFF000000.toInt(), 0xFF0B0B0B.toInt(), 0xFFEDEDED.toInt(), 0xFF9A9A9A.toInt(), 0xFFE0E0E0.toInt(), 0xFF000000.toInt(), 0xFF2E2E2E.toInt(), 0xFFFFFFFF.toInt(), 0xFF161616.toInt(), 0xFF1A1A1A.toInt(), 0xFFEDEDED.toInt(), 0xFF3A3A3A.toInt(), 0xFFFFFFFF.toInt(), 0xFF222222.toInt(), 0xFF0B0B0B.toInt(), 0xFF666666.toInt(), 0xFFFF8A80.toInt()),
    )

    fun find(id: String): AppTheme = all.firstOrNull { it.id == id } ?: all[0]
}
