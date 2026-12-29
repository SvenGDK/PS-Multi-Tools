package com.psmultitools.app.tools.packages

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import com.psmultitools.app.theme.*
import com.psmultitools.app.ui.Hint
import com.psmultitools.app.ui.SearchInput
import com.psmultitools.app.ui.Text
import com.psmultitools.core.packages.Ps5PackageTable
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.t
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.withContext

/** A table of a package with its search. Tables with the files of a game have more than 100,000 rows. */
internal class SearchedTable(private val table: Ps5PackageTable) {
    val title: String get() = table.title
    val count: Int get() = table.rows.size

    var search by mutableStateOf("")

    /** The rows that the search has found. */
    var rows by mutableStateOf(table.rows)
        private set

    private val name = table.columns.indexOf(t("Name"))
    private val value = table.columns.indexOf(t("Value"))
    private val numbers = setOf(table.columns.indexOf(t("Size")), table.columns.indexOf(t("Unpacked")))

    /** The first words of a row: its name, or the first cell when it has none. */
    fun nameOf(row: List<String>): String = row.getOrNull(name).orEmpty().ifEmpty { Texts.titled(table.columns[0], row[0]) }

    fun valueOf(row: List<String>): String = row.getOrNull(value).orEmpty()

    /** All other cells with the titles of their columns, because phones have no room for a real table. */
    fun othersOf(row: List<String>): String {
        val first = if (row.getOrNull(name).isNullOrEmpty()) 0 else name
        return Texts.listOf(row.indices.filter { it != first && it != value && row[it].isNotEmpty() }.map { Texts.titled(table.columns[it], if (it in numbers) numberOf(row[it]) else row[it]) })
    }

    private fun numberOf(text: String): String = text.toLongOrNull()?.let(Texts::number) ?: text

    suspend fun refresh() {
        val wanted = search.trim()
        rows = if (wanted.isEmpty()) table.rows else withContext(Dispatchers.Default) {
            table.rows.filterIndexed { index, row ->
                // The next letter of the user makes the rest of this search needless.
                if (index and 0xFFF == 0) ensureActive()
                row.any { it.contains(wanted, ignoreCase = true) }
            }
        }
    }
}

@Composable
internal fun TableEffects(table: SearchedTable) = LaunchedEffect(table, table.search) { table.refresh() }

/** The rows of a table for a page that scrolls. The page also needs [TableEffects]. */
internal fun LazyListScope.tableRows(table: SearchedTable) {
    item("table.search") { Row(Modifier.fillMaxWidth().padding(bottom = 8.dp)) { SearchInput(table.search, { table.search = it }, t("Filter the list"), Modifier.weight(1f)) } }
    if (table.rows.isEmpty()) item("table.none") { Hint(t("Nothing found."), Modifier.padding(horizontal = 16.dp, vertical = 12.dp)) }
    cardRows("table", table.rows) { row, modifier ->
        SelectionContainer {
            Column(modifier.padding(horizontal = 16.dp, vertical = 9.dp), Arrangement.spacedBy(2.dp)) {
                val value = table.valueOf(row)
                Text(table.nameOf(row), style = if (value.isEmpty()) MaterialTheme.typography.bodyMedium else MaterialTheme.typography.labelMedium, color = if (value.isEmpty()) palette.fg else palette.fgMuted)
                if (value.isNotEmpty()) Text(value, style = MaterialTheme.typography.bodyMedium, color = palette.fg)
                val others = table.othersOf(row)
                if (others.isNotEmpty()) Hint(others)
            }
        }
    }
}
