# Test di CleanRhizo. Uso: Rscript tests/run-tests.R [percorso/CleanRhizo.qmd]
# Richiede solo i pacchetti dell'app (shiny, bslib). Il codice viene estratto dal
# chunk shinylive-r di CleanRhizo.qmd e gira in R nativo, non in WebR.
# tests/data/example_winrhizo.txt e' un file sintetico, non un vero export WinRhizo.

script <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))
root   <- dirname(dirname(normalizePath(script)))
args   <- commandArgs(TRUE)
qmd    <- if (length(args)) args[1] else file.path(root, "CleanRhizo.qmd")

src   <- readLines(qmd, encoding = "UTF-8")
start <- grep("^```\\{shinylive-r\\}", src)
end   <- grep("^```$", src); end <- end[end > start][1]
code  <- src[(start + 1):(end - 1)]
code  <- code[!grepl("^shinyApp\\(", code)]
eval(parse(text = code, encoding = "UTF-8"), envir = globalenv())

n_pass <- 0L
failed <- character()
test <- function(name, expr) {
  ok <- tryCatch(suppressWarnings(isTRUE(expr)), error = function(e) {
    message("  errore: ", conditionMessage(e)); FALSE
  })
  if (ok) n_pass <<- n_pass + 1L else failed <<- c(failed, name)
  cat(if (ok) "ok   " else "FAIL ", name, "\n", sep = "")
}

# ── Costruzione dei file di prova ────────────────────────────────────────────
HDR <- "RHIZO 2021a\tAnalysis Date Time\tLength(cm)\tTips"
write_ids <- function(ids) {
  f <- tempfile(fileext = ".txt")
  writeLines(c(HDR, "COLOR\t\t\t",
               paste(ids, "2026-01-01", seq_along(ids) * 1.5, seq_along(ids), sep = "\t")), f)
  f
}
write_raw <- function(...) { f <- tempfile(fileext = ".txt"); writeBin(c(...), f); f }
hdr_raw <- charToRaw(paste0(HDR, "\n"))
row_raw <- function(id) c(id, charToRaw("\t2026-01-01\t1.5\t2\n"))
html    <- function(x) paste(as.character(x$html), collapse = "")
upload  <- function(f) list(datapath = f, name = "prova.txt")

# ── Lettura del file ─────────────────────────────────────────────────────────
example <- file.path(root, "tests", "data", "example_winrhizo.txt")
d <- parse_winrhizo(example)
test("esempio: 24 campioni, sub-header scartati", nrow(d) == 24 && !any(d$SampleId %in% c("COLOR", "LINK", "DEV", "AXIS")))
test("la prima colonna diventa SampleId", colnames(d)[1] == "SampleId" && attr(d, "orig_id_col") == "RHIZO 2021a")
test("qualsiasi versione di WinRhizo", {
  f <- tempfile(); writeLines(c(sub("2021a", "2019a", HDR), "A_1\t2026\t1.5\t2"), f)
  colnames(parse_winrhizo(f))[1] == "SampleId"
})
test("virgola decimale convertita, data intatta", {
  f <- tempfile(); writeLines(c(HDR, "A_1\t12,5,2026\t12,345\t2"), f)
  x <- parse_winrhizo(f); x$`Length(cm)` == "12.345" && x$`Analysis Date Time` == "12,5,2026"
})
test("nessuna riga di dati: errore chiaro", {
  f <- tempfile(); writeLines(c(HDR, "COLOR\t\t\t"), f)
  inherits(tryCatch(parse_winrhizo(f), error = identity), "error")
})

# ── Codifiche ────────────────────────────────────────────────────────────────
test("UTF-8 con BOM", {
  x <- parse_winrhizo(write_raw(as.raw(c(0xEF, 0xBB, 0xBF)), hdr_raw, row_raw(charToRaw("Prè_1"))))
  colnames(x)[1] == "SampleId" && x$SampleId == "Prè_1"
})
test("Latin-1", parse_winrhizo(write_raw(hdr_raw, row_raw(c(charToRaw("Pr"), as.raw(0xE8), charToRaw("_1")))))$SampleId == "Prè_1")
test("Windows-1252", parse_winrhizo(write_raw(hdr_raw, row_raw(c(charToRaw("T"), as.raw(0x80), charToRaw("_1")))))$SampleId == "T€_1")

# ── Trattamenti e repliche ───────────────────────────────────────────────────
test("schema 1", extract_treatment("100_PPM_UREA_3", 1) == "100_PPM_UREA" && extract_replicate_levels("100_PPM_UREA_3", 1)[[1]] == "3")
test("schema 2", {
  l <- extract_replicate_levels("100_PPM_UREA.2.1", 2)
  extract_treatment("100_PPM_UREA.2.1", 2) == "100_PPM_UREA" && l[[1]] == "2" && l[[2]] == "1"
})
test("nome fuori schema: gli altri campioni non cambiano", identical(extract_replicate_levels(c("A_1", "B", "C_3", "D_4"), 1)[[1]], c("1", NA, "3", "4")))
test("schema manuale", {
  r <- apply_manual_scheme(c("X_Y.1.2", "bad"), c("Treatment", "Treatment", "Pot", "Plant"))
  r$treatment[1] == "X_Y" && r$pot[1] == "1" && r$plant[1] == "2" && identical(r$ok, c(TRUE, FALSE))
})
test("separatori doppi, iniziali e finali: stesse parti", {
  all(vapply(c("A_1.2", "A__1.2", "A_1..2", "_A_1.2", "A_1.2_", "A _1.2"), function(id) {
    sp <- split_sampleid_tokens(id)
    identical(sp$tokens, c("A", "1", "2")) && length(sp$seps) == 2
  }, TRUE))
})
test("schema manuale: un separatore doppio non altera vaso e pianta", {
  r <- apply_manual_scheme(c("A_1.2", "A__1.2", "A_1..2", "_A_1.2"), c("Treatment", "Pot", "Plant"))
  all(r$ok) && all(r$treatment == "A") && all(r$pot == "1") && all(r$plant == "2")
})
test("schema manuale: nome di piu' parole con separatore doppio", {
  r <- apply_manual_scheme("X__Y.1.2", c("Treatment", "Treatment", "Pot", "Plant"))
  r$treatment == "X_Y" && r$pot == "1" && r$plant == "2"
})
test("nomi con parti diverse restano segnalati", {
  !apply_manual_scheme("A__1", c("Treatment", "Pot", "Plant"))$ok
})
test("nome senza parti: nessun errore", length(split_sampleid_tokens("__")$tokens) == 0 && length(split_sampleid_tokens("__")$seps) == 0)

# ── Formati, statistiche, esportazione ───────────────────────────────────────
wide <- data.frame(SampleId = c("A.1.1", "A.1.2", "A.2.1", "A.2.2"), treatment = "A", pot = c("1", "1", "2", "2"),
                   plant = c("1", "2", "1", "2"), L = c("1", "3", "5", "7"), Note = c("a", "b", "c", "d"), stringsAsFactors = FALSE)
test("pivot_long: una riga per parametro", {
  l <- pivot_long(wide); nrow(l) == 8 && all(c("parameter", "value") %in% colnames(l))
})
test("piante mediate per vaso: n = vasi", {
  a <- compute_mean_se(collapse_to_unit(wide, "L"), "L"); a$n == 2 && a$mean == 4 && a$se == 2
})
test("parametri del grafico solo numerici", identical(get_available_chart_params(wide), "L"))
test("CSV: virgolette solo dove servono", {
  identical(df_to_csv_string(data.frame(a = c("N;P", "ok"), b = c('x"y', NA))), 'a;b\n"N;P";"x""y"\nok;')
})
test("base64 corretto, con padding", {
  all(vapply(list(charToRaw("M"), charToRaw("Ma"), charToRaw("Man")), base64_encode_raw, "") == c("TQ==", "TWE=", "TWFu"))
})
test("jitter riproducibile", {
  draw <- function() {
    f <- tempfile(fileext = ".png"); png(f, 300, 300)
    draw_chart(wide, "L", show_jitter = TRUE); dev.off()
    unname(tools::md5sum(f))
  }
  identical(draw(), draw())
})

# ── Traduzioni ───────────────────────────────────────────────────────────────
test("stesse chiavi in tutte le lingue", all(vapply(TR, function(x) setequal(names(x), names(TR$en)), TRUE)))

# ── Richieste a Google solo dopo il consenso ─────────────────────────────────
test("analytics solo dopo il consenso", {
  gated <- paste(readLines(qmd, encoding = "UTF-8"), collapse = "\n")
  yml   <- readLines(file.path(root, "_quarto.yml"), encoding = "UTF-8")
  !any(grepl("^\\s*google-analytics:", yml)) &&
    grepl('type="text/plain" cookie-consent="tracking">[^<]*googletagmanager', gated)
})
test("nessun font scaricato da Google", {
  scss <- readLines(file.path(root, "CleanRhizo.scss"), encoding = "UTF-8")
  yml  <- readLines(file.path(root, "_quarto.yml"), encoding = "UTF-8")
  any(grepl("^\\$web-font-path:\\s*false;", scss)) && any(grepl("CleanRhizo.scss", yml, fixed = TRUE))
})

# ── Flusso completo nel server ───────────────────────────────────────────────
captured <- NULL
real_draw <- draw_chart
draw_chart <- function(df, params, ...) { captured <<- df; real_draw(df, params, ...) }

test("esempio: dal caricamento al grafico, long", {
  res <- FALSE
  testServer(server, {
    session$setInputs(file_in = upload(example))
    session$setInputs(sampleid_scheme = 2, clean_btn = 1)
    session$setInputs(trt_btn = 1)
    session$setInputs(pivot_long = TRUE, pivot_btn = 1)
    session$setInputs(chart_btn = 1)
    a <- compute_mean_se(collapse_to_unit(captured, "Length(cm)"), "Length(cm)")
    res <<- nrow(rv$df_final) == 24 * 7 && !is.null(rv$chart_png_b64) && all(a$n == 3)
  })
  res
})
test("long con colonne vuote: nessun campione perso nel grafico", {
  res <- FALSE
  testServer(server, {
    session$setInputs(file_in = upload(write_ids(c("A_1", "A_2", "B_1", "B_2"))))
    session$setInputs(sampleid_scheme = 3, clean_btn = 1)
    session$setInputs(trt_btn = 1)
    session$setInputs(pivot_long = TRUE, pivot_btn = 1)
    session$setInputs(chart_btn = 1)
    a <- compute_mean_se(collapse_to_unit(captured, "Length(cm)"), "Length(cm)")
    res <<- nrow(captured) == 4 && identical(a$treatment, c("A", "B")) && all(a$n == 2)
  })
  res
})
test("nome fuori schema: avviso e cella vuota", {
  res <- FALSE
  testServer(server, {
    session$setInputs(file_in = upload(write_ids(c("A_1", "B", "C_3"))))
    session$setInputs(sampleid_scheme = 1, clean_btn = 1)
    p <- html(output$treatment_panel)
    res <<- grepl(TR$en$trt_scheme_mismatch, p, fixed = TRUE) && !grepl(">NA<", p, fixed = TRUE)
  })
  res
})
test("etichetta del formato: segue i dati, non l'interruttore", {
  res <- FALSE
  testServer(server, {
    session$setInputs(file_in = upload(write_ids(c("A_1", "B_1"))))
    session$setInputs(clean_btn = 1)
    session$setInputs(trt_btn = 1)
    session$setInputs(pivot_btn = 1)
    session$setInputs(pivot_long = TRUE)
    res <<- grepl('stat-val">wide<', html(output$final_preview_wrap))
  })
  res
})
test("nessuna colonna selezionata: errore, niente colonne predefinite", {
  res <- FALSE
  testServer(server, {
    session$setInputs(file_in = upload(write_ids(c("A_1", "B_1"))))
    session$setInputs(selected_cols = NULL, active_col_count = 0, clean_btn = 1)
    res <<- is.null(rv$df_clean) && identical(rv$error, TR$en$err_no_cols)
  })
  res
})
test("selezione non ancora inizializzata: colonne predefinite", {
  res <- FALSE
  testServer(server, {
    session$setInputs(file_in = upload(write_ids(c("A_1", "B_1"))))
    session$setInputs(clean_btn = 1)
    res <<- all(c("SampleId", "datetime", "Length(cm)", "Tips") %in% colnames(rv$df_clean))
  })
  res
})
test("colonna testuale esclusa dal grafico anche in long", {
  res <- FALSE
  f <- tempfile(fileext = ".txt")
  writeLines(c(paste0(HDR, "\tNote"), "A_1\t2026\t1.5\t2\tx", "B_1\t2026\t2.5\t3\ty"), f)
  testServer(server, {
    session$setInputs(file_in = upload(f))
    session$setInputs(selected_cols = c("SampleId", "Length(cm)", "Note"), active_col_count = 3, clean_btn = 1)
    session$setInputs(trt_btn = 1)
    session$setInputs(pivot_long = TRUE, pivot_btn = 1)
    p <- html(output$chart_panel)
    res <<- grepl('data-param="Length(cm)"', p, fixed = TRUE) && !grepl('data-param="Note"', p, fixed = TRUE)
  })
  res
})
test("contatore colonne tradotto", {
  res <- FALSE
  testServer(server, {
    session$setInputs(ui_lang = "it", file_in = upload(write_ids("A_1")))
    res <<- grepl("\\d+ di \\d+ colonne selezionate", html(output$col_selector_panel))
  })
  res
})
test("errore nel grafico: messaggio visibile, sessione e device integri", {
  res <- FALSE
  draw_chart <<- function(...) stop("boom")
  testServer(server, {
    session$setInputs(file_in = upload(write_ids(c("A_1", "B_1"))))
    session$setInputs(clean_btn = 1)
    session$setInputs(trt_btn = 1)
    session$setInputs(pivot_btn = 1)
    session$setInputs(chart_btn = 1)
    res <<- identical(rv$error, "boom") && dev.cur() == 1 && grepl("boom", html(output$error_panel), fixed = TRUE)
  })
  res
})
draw_chart <- real_draw

# ── Dati di esempio ──────────────────────────────────────────────────────────
test("dati di esempio incorporati: uguali al file di test", identical(EXAMPLE_WINRHIZO, readLines(example, encoding = "UTF-8")))
test("dati di esempio: 4 trattamenti con 3 vasi e 2 piante, morfologie distinte e aree coerenti", {
  x <- parse_winrhizo(example)
  trt <- extract_treatment(x$SampleId, 2)
  v <- function(col) as.numeric(x[[col]])
  m <- tapply(v("AvgDiam(mm)"), trt, mean); l <- tapply(v("Length(cm)"), trt, mean)
  all(table(trt) == 6) && length(unique(trt)) == 4 &&
    m[["100_PPM_NH4"]] > m[["CTRL"]] && m[["100_PPM_NO3"]] < m[["CTRL"]] &&
    l[["100_PPM_NH4"]] < l[["CTRL"]] && l[["100_PPM_NO3"]] > l[["100_PPM_UREA"]] &&
    all(abs(v("SurfArea(cm2)") / v("ProjArea(cm2)") - pi) < 0.01)
})
test("dati di esempio: caricati con lo schema giusto e segnalati come sintetici", {
  res <- FALSE
  testServer(server, {
    session$setInputs(example_btn = 1)
    chip <- html(output$file_info_chip)
    session$setInputs(clean_btn = 1)
    session$setInputs(trt_btn = 1)
    res <<- nrow(rv$df_raw) == 24 && rv$base_name == "example_winrhizo" &&
      grepl(TR$en$example_note, chip, fixed = TRUE) &&
      setequal(unique(rv$df_trt$treatment), c("CTRL", "100_PPM_UREA", "100_PPM_NH4", "100_PPM_NO3")) && "pot" %in% colnames(rv$df_trt)
  })
  res
})
test("dopo i dati di esempio l'utente puo' cambiare schema; un suo file non e' 'esempio'", {
  res <- FALSE
  testServer(server, {
    session$setInputs(example_btn = 1)
    session$setInputs(sampleid_scheme = 1, file_in = upload(write_ids(c("A_1", "B_1"))))
    session$setInputs(clean_btn = 1)
    session$setInputs(trt_btn = 1)
    res <<- !rv$is_example && "replicate" %in% colnames(rv$df_trt) && !grepl(TR$en$example_note, html(output$file_info_chip), fixed = TRUE)
  })
  res
})

# ── Ordine dei trattamenti ───────────────────────────────────────────────────
test("ordine predefinito: controllo per primo, poi alfabetico", {
  identical(order_treatments(c("B", "A", "ctrl", "A")), c("ctrl", "A", "B")) &&
    identical(order_treatments(c("100_PPM", "Control_1", "Z")), c("Control_1", "100_PPM", "Z")) &&
    identical(order_treatments(c("B", "T\u00e9moin")), c("T\u00e9moin", "B"))
})
test("ordine predefinito: nessun falso controllo dentro una parola", identical(order_treatments(c("Z", "Duck", "Uncontrolled")), c("Duck", "Uncontrolled", "Z")))
test("ordine scelto: ha la precedenza, nomi spariti scartati, nuovi in coda", {
  identical(order_treatments(c("A", "B", "C"), c("C", "A")), c("C", "A", "B")) &&
    identical(order_treatments(c("A", "B"), c("OLD", "B")), c("B", "A"))
})

# ── Tabella riassuntiva ──────────────────────────────────────────────────────
test("tabella: a livello di vaso, come il grafico", {
  x <- summary_table(wide, "L")
  x$n == 2 && x$mean == 4 && x$se == 2 && x$sd == sd(c(2, 6))
})
test("vasi con lo stesso numero da trattamenti uniti con un nome: restano unità distinte", {
  d <- data.frame(treatment = "X", pot = "1", L = c("1", "2", "10", "20"), stringsAsFactors = FALSE)
  attr(d, "unit_group") <- c("A", "A", "B", "B")
  s <- summary_table(d, "L")
  d0 <- d; attr(d0, "unit_group") <- NULL   # senza gruppo: il vaso si riconosce dal solo numero
  s$n == 2 && s$mean == 8.25 && qc_balance(d)$n == 2 && summary_table(d0, "L")$n == 1
})
test("vasi nel flusso completo: due trattamenti rinominati uguali tengono i loro vasi", {
  res <- FALSE
  testServer(server, {
    session$setInputs(example_btn = 1)
    session$setInputs(clean_btn = 1)
    ids <- paste0("trt_", rv$upload_n, "_", 13:24)   # 100_PPM_NH4 e 100_PPM_NO3
    do.call(session$setInputs, setNames(as.list(rep("N", 12)), ids))
    session$setInputs(trt_btn = 1)
    bal <- html(output$qc_stats)
    session$setInputs(pivot_btn = 1)
    x <- summary_df()
    res <<- all(x$n[x$treatment == "N"] == 6) && all(x$n[x$treatment == "CTRL"] == 3) &&
      grepl("N 6.", bal, fixed = TRUE)
  })
  res
})
test("tabella: n = 1 ha SD e SE vuoti, non zero", {
  x <- format_summary(summary_table(data.frame(treatment = c("A", "A", "B"), L = c("1", "3", "5"), stringsAsFactors = FALSE), "L"))
  b <- x[x$treatment == "B", ]
  b$n == 1 && b$mean == "5" && is.na(b$sd) && is.na(b$se) && grepl("L;B;1;5;;$", df_to_csv_string(x))
})
test("tabella: trattamento senza valori per un parametro resta visibile con n = 0", {
  x <- summary_table(data.frame(treatment = c("A", "B"), L = c("1", "x"), stringsAsFactors = FALSE), "L")
  identical(x$n, c(1L, 0L)) && is.na(x$mean[2])
})
test("tabella: segue l'ordine dei trattamenti e dei parametri", {
  d <- data.frame(treatment = c("A", "B"), L = c("1", "2"), M = c("3", "4"), stringsAsFactors = FALSE)
  x <- summary_table(d, c("M", "L"), trt_order = c("B", "A"))
  identical(x$parameter, c("M", "M", "L", "L")) && identical(x$treatment, c("B", "A", "B", "A"))
})
test("tabella: numeri leggibili, niente notazione scientifica", {
  x <- format_summary(data.frame(parameter = "p", treatment = "A", n = 2L, mean = 1e5, sd = 0.000012345678, se = 12345.678, stringsAsFactors = FALSE))
  x$mean == "100000" && x$sd == "0.000012346" && x$se == "12346"
})
test("tabella: nel flusso completo, scaricabile e indipendente dal formato long", {
  res <- FALSE
  testServer(server, {
    session$setInputs(example_btn = 1)
    session$setInputs(clean_btn = 1)
    session$setInputs(trt_btn = 1)
    session$setInputs(pivot_long = TRUE, pivot_btn = 1)
    x <- summary_df()
    l <- x[x$parameter == "Length(cm)", ]
    res <<- nrow(x) == 7 * 4 && l$treatment[1] == "CTRL" && all(l$n == 3) && l$mean[1] == "108.75" &&
      grepl(TR$en$summary_pot_note, html(output$summary_panel), fixed = TRUE)
  })
  res
})

# ── Tipi di grafico, % del controllo, formati ────────────────────────────────
test("% del controllo: la media del riferimento vale 100", {
  u <- data.frame(treatment = c("C", "C", "T"), L = c(2, 4, 6))
  p <- to_pct_of_control(u, "L", "C")
  isTRUE(all.equal(mean(p$L[p$treatment == "C"]), 100)) && isTRUE(all.equal(p$L[3], 200))
})
test("% del controllo: riferimento a zero o senza dati non produce numeri", {
  u <- data.frame(treatment = c("C", "T"), L = c(0, 6))
  is.null(to_pct_of_control(u, "L", "C")) && is.null(to_pct_of_control(u, "L", "ASSENTE"))
})
chart_spec <- function(...) {
  d <- data.frame(treatment = c("C", "C", "T", "T", "S"), L = c("1", "3", "5", "7", "9"), `A(cm)` = c("2", "2", "2", "2", "2"),
                  stringsAsFactors = FALSE, check.names = FALSE)
  modifyList(list(df = d, params = c("L", "A(cm)")), list(...))
}
is_file_type <- function(f, magic) identical(readBin(f, "raw", length(magic)), magic)
for (ty in c("bar", "box", "points")) for (pc in c(FALSE, TRUE)) for (ji in c(FALSE, TRUE)) local({
  ty <- ty; pc <- pc; ji <- ji
  test(sprintf("grafico %s, pct=%s, jitter=%s: PNG e PDF, anche con valori identici e n = 1", ty, pc, ji), {
    png_f <- tempfile(); pdf_f <- tempfile()
    render_chart_file(chart_spec(type = ty, pct = pc, show_jitter = ji), png_f, "png")
    render_chart_file(chart_spec(type = ty, pct = pc, show_jitter = ji), pdf_f, "pdf")
    is_file_type(png_f, as.raw(c(0x89, 0x50, 0x4E, 0x47))) && is_file_type(pdf_f, charToRaw("%PDF")) && dev.cur() == 1
  })
})
test("palette: 3 disponibili, npg invariata, colori ripetuti oltre il limite", {
  npg <- adjustcolor(PALETTES$npg, alpha.f = 0.8)
  identical(get_palette("npg", 3), npg[1:3]) && identical(get_palette("npg", 12)[11], npg[1]) &&
    length(get_palette("okabe", 9)) == 9 && identical(get_palette("okabe", 9)[9], get_palette("okabe", 1)) &&
    identical(names(PALETTES), c("npg", "okabe"))
})
test("palette grigi: sempre diversi, anche con molti trattamenti", {
  all(vapply(c(1, 2, 12), function(n) length(unique(get_palette("gray", n))) == n, TRUE))
})
test("palette sconosciuta: usa quella predefinita", identical(get_palette("boh", 2), get_palette(DEFAULT_PALETTE, 2)))
for (pl in c("npg", "okabe", "gray")) local({
  pl <- pl
  test(sprintf("palette %s: la figura cambia con la palette, stesso trattamento stesso colore", pl), {
    cols <- function(ord) {
      f <- tempfile(); png(f, 300, 300)
      on.exit(dev.off())
      draw_chart(chart_spec()$df, "L", palette = pl, trt_order = ord)
    }
    a <- cols(c("C", "S", "T")); b <- cols(c("T", "S", "C"))
    identical(a, b) && identical(unname(a), get_palette(pl, 3))
  })
})
test("grafico: riferimento a zero, pannello con messaggio e nessun errore", {
  f <- tempfile()
  d <- data.frame(treatment = c("C", "T"), L = c("0", "2"), stringsAsFactors = FALSE)
  render_chart_file(list(df = d, params = "L", pct = TRUE), f, "png"); file.size(f) > 0
})
test("PDF: accenti ed euro nei nomi dei trattamenti", {
  f <- tempfile(fileext = ".pdf")
  d <- data.frame(treatment = c("Pr\u00e8", "T\u20ac"), L = c("1", "2"), stringsAsFactors = FALSE)
  w <- character()
  withCallingHandlers(render_chart_file(list(df = d, params = "L"), f, "pdf"),
                      warning = function(c) { w <<- c(w, conditionMessage(c)); invokeRestart("muffleWarning") })
  !length(w) && is_file_type(f, charToRaw("%PDF"))
})
test("SVG: file valido oppure errore chiaro se cairo manca, senza device aperti", {
  f <- tempfile(fileext = ".svg")
  r <- tryCatch({ render_chart_file(chart_spec(), f, "svg", "non disponibile"); "ok" }, error = conditionMessage)
  dev.cur() == 1 && (r == "non disponibile" || (r == "ok" && any(grepl("<svg", readLines(f, 5)))))
})
test("palette: scheda attiva predefinita e scelta conservata ai re-render", {
  res <- FALSE
  active <- function(p, value) grepl(paste0('class="chart-type-card active" onclick="setChartChoice(this, &#39;chart_palette&#39;, &#39;', value), p, fixed = TRUE)
  testServer(server, {
    session$setInputs(example_btn = 1)
    session$setInputs(clean_btn = 1)
    session$setInputs(trt_btn = 1)
    session$setInputs(pivot_btn = 1)
    ok1 <- active(html(output$chart_panel), "npg")
    session$setInputs(chart_palette = "gray")
    session$setInputs(ui_lang = "it")
    res <<- ok1 && active(html(output$chart_panel), "gray") && !active(html(output$chart_panel), "npg")
  })
  res
})
test("le scelte del grafico arrivano al disegno; i download riusano il grafico mostrato", {
  res <- FALSE
  args <- NULL
  draw_chart <<- function(df, params, ...) { args <<- list(...); real_draw(df, params, ...) }
  testServer(server, {
    session$setInputs(example_btn = 1)
    session$setInputs(clean_btn = 1)
    session$setInputs(trt_btn = 1)
    session$setInputs(pivot_btn = 1)
    session$setInputs(chart_type = "box", chart_palette = "okabe", trt_order = c("100_PPM_UREA", "100_PPM_NO3", "100_PPM_NH4", "CTRL"), show_pct = TRUE, chart_params = "Tips")
    session$setInputs(chart_btn = 1)
    ok1 <- args$type == "box" && args$palette == "okabe" && isTRUE(args$pct) && identical(args$trt_order, c("100_PPM_UREA", "100_PPM_NO3", "100_PPM_NH4", "CTRL"))
    session$setInputs(chart_type = "points", chart_palette = "gray", show_pct = FALSE)
    session$setInputs(dl_pdf_btn = 1)
    res <<- ok1 && args$type == "box" && args$palette == "okabe" && isTRUE(args$pct) && is.null(rv$error) && !is.null(rv$chart_png_b64)
  })
  draw_chart <<- real_draw
  res
})

# ── Più file ─────────────────────────────────────────────────────────────────
f_a <- write_ids(c("A_1", "A_2"))
f_b <- tempfile(fileext = ".txt")
writeLines(c("RHIZO 2019a\tAnalysis Date Time\tLength(cm)", "B_1\t2026-01-02\t2.5"), f_b)
test("più file: righe unite, colonne mancanti vuote, file di origine", {
  x <- read_winrhizo_files(c(f_a, f_b), c("a.txt", "b.txt"))
  nrow(x) == 3 && identical(x$source_file, c("a.txt", "a.txt", "b.txt")) && x$Tips[3] == "" &&
    identical(attr(x, "missing_cols"), "Tips") && attr(x, "n_files") == 2 &&
    attr(x, "orig_id_col") == "RHIZO 2021a, RHIZO 2019a"
})
test("un solo file: nessuna colonna source_file, nessun avviso", {
  x <- read_winrhizo_files(f_a, "a.txt")
  !"source_file" %in% colnames(x) && !length(attr(x, "missing_cols")) && attr(x, "n_files") == 1
})
test("più file: l'errore dice quale file non si legge", {
  bad <- tempfile(); writeLines(c(HDR, "COLOR\t\t\t"), bad)
  grepl("^rotto\\.txt: ", tryCatch(read_winrhizo_files(c(f_a, bad), c("a.txt", "rotto.txt")), error = conditionMessage))
})
test("più file nel server: nome unito, conteggio file e avviso sulle colonne", {
  res <- FALSE
  testServer(server, {
    session$setInputs(file_in = data.frame(name = c("a.txt", "b.txt"), datapath = c(f_a, f_b), stringsAsFactors = FALSE))
    chip <- html(output$file_info_chip)
    session$setInputs(clean_btn = 1)
    res <<- nrow(rv$df_raw) == 3 && rv$base_name == "a_merged" && "source_file" %in% colnames(rv$df_clean) &&
      grepl(TR$en$files_merged(2), chip, fixed = TRUE) && grepl(TR$en$files_cols_warning, chip, fixed = TRUE) &&
      grepl("3 samples · 4 columns", chip, fixed = TRUE)
  })
  res
})
test("source_file resta un identificativo, non un parametro", {
  d <- data.frame(SampleId = "A_1", treatment = "A", source_file = "12", L = "2", stringsAsFactors = FALSE)
  identical(get_available_chart_params(d), "L") && identical(unique(pivot_long(d)$parameter), "L")
})

# ── Tratti derivati ──────────────────────────────────────────────────────────
test("tratti derivati: apici e biforcazioni per cm, vuoti se la lunghezza è zero o mancante", {
  d <- add_derived_traits(data.frame(`Length(cm)` = c("10", "0", "x"), Tips = c("25", "3", "4"),
                                     Forks = c("40", "1", "2"), check.names = FALSE, stringsAsFactors = FALSE))
  identical(d$`TipsPerLength(1/cm)`, c("2.5000", "", "")) && identical(d$`ForksPerLength(1/cm)`, c("4.0000", "", ""))
})
test("tratti derivati: solo se ci sono le colonne di partenza",
     !any(names(DERIVED_TRAITS) %in% colnames(add_derived_traits(data.frame(`Length(cm)` = "1", check.names = FALSE)))))
test("tratti derivati: tratteggiati, non selezionati di default, poi nella tabella", {
  res <- FALSE
  testServer(server, {
    session$setInputs(example_btn = 1)
    pills <- html(output$col_selector_panel)
    session$setInputs(clean_btn = 1)
    ok0 <- !"TipsPerLength(1/cm)" %in% colnames(rv$df_clean)
    session$setInputs(selected_cols = c("SampleId", "Length(cm)", "Tips", "TipsPerLength(1/cm)"), active_col_count = 4, clean_btn = 2)
    session$setInputs(trt_btn = 1)
    session$setInputs(pivot_btn = 1)
    x <- summary_df()
    v <- x$mean[x$parameter == "TipsPerLength(1/cm)" & x$treatment == "CTRL"]
    res <<- ok0 && grepl('col-toggle excluded col-derived" data-col="TipsPerLength(1/cm)"', pills, fixed = TRUE) &&
      grepl(TR$en$derived_note, pills, fixed = TRUE) && length(v) == 1 && abs(as.numeric(v) - 2) < 0.01
  })
  res
})

# ── Controllo qualità ────────────────────────────────────────────────────────
test("data e ora: formati comuni, giorno/mese prima di mese/giorno, NULL se illeggibili", {
  a <- parse_scan_time(c("2026-03-11 10:01:00", "2026-03-11 09:00:00"))
  b <- parse_scan_time(c("11/03/2026 10:01", "25/03/2026 10:01"))
  u <- parse_scan_time(c("03/25/2026 10:01:00", "03/11/2026 10:01:00"))
  p <- parse_scan_time("3/25/2026 2:05:00 PM")
  a[1] > a[2] && format(b[1], "%m-%d") == "03-11" && format(u[1], "%m-%d") == "03-25" &&
    format(p, "%H:%M") == "14:05" && is.null(parse_scan_time(c("ieri", ""))) && is.null(parse_scan_time(""))
})
qd <- data.frame(SampleId = c("A_1", "B_1", "A_1", "A_1"),
                 datetime = c("2026-03-11 10:00:00", "2026-03-11 10:05:00", "2026-03-12 09:00:00", "2026-03-10 08:00:00"),
                 stringsAsFactors = FALSE)
test("duplicati: si tiene la scansione più recente per data e ora", {
  d <- qc_duplicates(qd); identical(d$rows, c(1L, 3L, 4L)) && identical(d$older, c(1L, 4L)) && d$by_time
})
test("duplicati: senza data leggibile si tiene l'ultima del file", {
  q2 <- qd; q2$datetime <- "?"
  d <- qc_duplicates(q2); identical(d$older, c(1L, 3L)) && !d$by_time
})
test("controlli: mancanti, zeri solo nelle misure di dimensione, outlier con almeno 5 campioni", {
  d <- data.frame(SampleId = paste0("A_", 1:6), treatment = c(rep("A", 5), "B"),
                  `Length(cm)` = c("10", "11", "10.5", "40", "0", "9"), Crossings = c("0", "1", "", "2", "1", "1"),
                  check.names = FALSE, stringsAsFactors = FALSE)
  x <- qc_check(d, c("Length(cm)", "Crossings"))
  has <- function(r, i, p) any(x$row == r & x$issue == i & x$parameter == p)
  has(5, "zero", "Length(cm)") && !any(x$issue == "zero" & x$parameter == "Crossings") &&
    has(3, "missing", "Crossings") && has(4, "outlier", "Length(cm)") && !any(x$row == 6)
})
test("controlli: meno di 5 campioni per trattamento, nessun outlier cercato", {
  d <- data.frame(treatment = "A", `Length(cm)` = c("10", "11", "10.5", "90"), check.names = FALSE, stringsAsFactors = FALSE)
  !nrow(qc_check(d, "Length(cm)"))
})
test("controlli: outlier su scala logaritmica, solo sulle misure principali", {
  d <- data.frame(treatment = "A", `Length(cm)` = c("100", "110", "95", "105", "102", "4"),
                  Tips = c("100", "110", "95", "105", "102", "4000"), check.names = FALSE, stringsAsFactors = FALSE)
  x <- qc_check(d, c("Length(cm)", "Tips"))
  identical(x$row, 6L) && x$issue == "outlier" && x$parameter == "Length(cm)"
})
test("controlli: duplicati solo con la colonna SampleId", !length(qc_duplicates(data.frame(x = c("A", "A")))$rows))
test("dati di esempio: nessuna segnalazione", {
  x <- parse_winrhizo(example)
  x$treatment <- extract_treatment(x$SampleId, 2)
  !nrow(qc_check(x, intersect(WR_NUMERIC_HINT, colnames(x))))
})
test("bilanciamento: vasi per trattamento", {
  b <- qc_balance(data.frame(treatment = c("A", "A", "A", "B", "B"), pot = c("1", "1", "2", "1", "1")))
  identical(b$treatment, c("A", "B")) && identical(b$n, c(2L, 1L))
})
test("report QC: segnalazioni ed esclusioni manuali", {
  d <- data.frame(SampleId = c("A_1", "A_2", "A_3"), treatment = "A", stringsAsFactors = FALSE)
  iss <- data.frame(row = 2L, issue = "zero", parameter = "L", value = "0", stringsAsFactors = FALSE)
  r <- qc_report(d, iss, c(2L, 3L))
  identical(r$SampleId, c("A_2", "A_3")) && identical(r$issue, c("zero", "manual")) && all(r$excluded)
})
test("controllo qualità: escludere un campione aggiorna tabella e file finale", {
  res <- FALSE
  testServer(server, {
    session$setInputs(example_btn = 1)
    session$setInputs(clean_btn = 1)
    session$setInputs(trt_btn = 1)
    session$setInputs(pivot_btn = 1)
    ok0 <- !is.null(rv$df_final) && grepl(TR$en$qc_none, html(output$qc_panel), fixed = TRUE)
    session$setInputs(qc_toggle = list(row = 1, include = FALSE))
    ok1 <- is.null(rv$df_final) && identical(rv$excluded, 1L)
    session$setInputs(pivot_btn = 2)
    x <- summary_df()
    l <- x[x$parameter == "Length(cm)" & x$treatment == "CTRL", ]
    ok2 <- nrow(rv$df_final) == 23 && l$n == 3 && l$mean == "109" &&
      grepl(TR$en$stat_excluded, html(output$final_preview_wrap), fixed = TRUE)
    session$setInputs(qc_toggle = list(row = 1, include = TRUE))
    res <<- ok0 && ok1 && ok2 && !length(rv$excluded) && is.null(rv$df_final)
  })
  res
})
test("controllo qualità: duplicati più vecchi esclusi con un clic, report e tutti esclusi", {
  res <- FALSE
  f <- tempfile(fileext = ".txt")
  writeLines(c(HDR, "A_1\t2026-01-01 10:00:00\t1.5\t2", "A_2\t2026-01-01 10:01:00\t2.5\t3",
               "A_1\t2026-01-02 10:00:00\t1.6\t2", "B_1\t2026-01-01 10:02:00\t3\t4"), f)
  testServer(server, {
    session$setInputs(file_in = upload(f))
    session$setInputs(clean_btn = 1)
    session$setInputs(trt_btn = 1)
    p <- html(output$qc_panel)
    session$setInputs(qc_drop_dups = 1)
    session$setInputs(pivot_btn = 1)
    r <- qc_report(rv$df_trt, qc()$issues, rv$excluded)
    ok <- grepl(TR$en$qc_dups_by_time, p, fixed = TRUE) && identical(rv$excluded, 1L) && nrow(rv$df_final) == 3 &&
      identical(r$excluded, c(TRUE, FALSE))
    for (i in 2:4) session$setInputs(qc_toggle = list(row = i, include = FALSE))
    session$setInputs(pivot_btn = 2)
    res <<- ok && is.null(rv$df_final) && identical(rv$error, TR$en$qc_all_excluded)
  })
  res
})
test("controllo qualità: repliche sbilanciate segnalate tra i conteggi", {
  res <- FALSE
  testServer(server, {
    session$setInputs(file_in = upload(write_ids(c("A_1", "A_2", "B_1"))))
    session$setInputs(clean_btn = 1)
    session$setInputs(trt_btn = 1)
    s <- html(output$qc_stats)
    res <<- grepl(TR$en$qc_balance_lbl, s, fixed = TRUE) && grepl("A 2 · B 1", s, fixed = TRUE) &&
      grepl(TR$en$qc_single, s, fixed = TRUE)
  })
  res
})

# ── Stato dell'interfaccia ───────────────────────────────────────────────────
test("grafico: nessun parametro selezionato dà un errore, anche dopo un cambio di lingua", {
  res <- FALSE
  testServer(server, {
    session$setInputs(example_btn = 1)
    session$setInputs(clean_btn = 1)
    session$setInputs(trt_btn = 1)
    session$setInputs(pivot_btn = 1)
    session$setInputs(chart_params = NULL, chart_param_count = 0)
    session$setInputs(chart_btn = 1)
    ok <- is.null(rv$chart_png_b64) && identical(rv$error, TR$en$err_no_params) &&
      grepl(TR$en$err_no_params, html(output$error_panel), fixed = TRUE)
    session$setInputs(ui_lang = "it")
    ok2 <- !grepl("chart-param-toggle active", html(output$chart_panel), fixed = TRUE)
    session$setInputs(example_btn = 2)
    res <<- ok && ok2 && is.null(rv$chart_sel)
  })
  res
})
test("colonne: 'Deseleziona tutte' resta tale dopo un cambio di lingua", {
  res <- FALSE
  testServer(server, {
    session$setInputs(file_in = upload(write_ids(c("A_1", "B_1"))))
    session$setInputs(selected_cols = NULL, active_col_count = 0)
    session$setInputs(ui_lang = "it")
    p <- html(output$col_selector_panel)
    res <<- !grepl("col-toggle active", p, fixed = TRUE) && grepl("0 di 5 colonne", p, fixed = TRUE)
  })
  res
})
test("schema o nomi cambiati dopo i trattamenti: passaggi successivi da rigenerare, con avviso", {
  res <- FALSE
  testServer(server, {
    session$setInputs(example_btn = 1)
    session$setInputs(clean_btn = 1)
    session$setInputs(trt_btn = 1)
    session$setInputs(pivot_btn = 1)
    session$setInputs(sampleid_scheme = 1)
    ok1 <- is.null(rv$df_trt) && is.null(rv$df_final) && grepl(TR$en$trt_stale, html(output$trt_stale_ui), fixed = TRUE)
    session$setInputs(trt_btn = 2)
    ok2 <- "replicate" %in% colnames(rv$df_trt) && !rv$trt_stale
    session$setInputs(trt_edit = 1)
    ok3 <- is.null(rv$df_trt) && rv$trt_stale
    session$setInputs(clean_btn = 2)
    res <<- ok1 && ok2 && ok3 && !rv$trt_stale
  })
  res
})
test("controllo qualità: re-includere un campione toglie l'errore 'tutti esclusi'", {
  res <- FALSE
  testServer(server, {
    session$setInputs(file_in = upload(write_ids(c("A_1", "B_1"))))
    session$setInputs(clean_btn = 1)
    session$setInputs(trt_btn = 1)
    for (i in 1:2) session$setInputs(qc_toggle = list(row = i, include = FALSE))
    session$setInputs(pivot_btn = 1)
    ok <- identical(rv$error, TR$en$qc_all_excluded)
    session$setInputs(qc_toggle = list(row = 1, include = TRUE))
    res <<- ok && is.null(rv$error)
  })
  res
})
test("dopo i dati di esempio, un file dell'utente torna allo schema scelto dall'utente", {
  res <- FALSE
  testServer(server, {
    session$setInputs(example_btn = 1)
    ok0 <- scheme() == 2
    session$setInputs(file_in = upload(write_ids(c("A_1", "B_1"))))
    ok1 <- scheme() == 1
    session$setInputs(sampleid_scheme = 3)
    session$setInputs(example_btn = 2)
    session$setInputs(file_in = upload(write_ids("C_1")))
    res <<- ok0 && ok1 && scheme() == 3
  })
  res
})
test("cambio lingua: il campo file mostra ancora il file caricato", {
  res <- FALSE
  testServer(server, {
    session$setInputs(file_in = upload(write_ids("A_1")))
    session$setInputs(ui_lang = "fr")
    p <- html(output$step1_panel)
    session$setInputs(example_btn = 1)
    session$setInputs(ui_lang = "it")
    res <<- grepl('value="prova.txt"', p, fixed = TRUE) && !grepl('value="prova.txt"', html(output$step1_panel), fixed = TRUE)
  })
  res
})
test("schema manuale senza parti 'Trattamento': nome intero come trattamento e avviso", {
  r <- apply_manual_scheme(c("A_1_2", "B_3_4"), c("Ignore", "Pot", "Plant"))
  ok <- identical(r$treatment, c("A_1_2", "B_3_4")) && identical(r$pot, c("1", "3")) &&
    apply_manual_scheme("A_1.B", c("Treatment", "Pot", "Treatment"))$treatment == "A.B"
  res <- FALSE
  testServer(server, {
    session$setInputs(file_in = upload(write_ids(c("A_1", "B_1"))))
    session$setInputs(sampleid_scheme = 3, clean_btn = 1)
    session$setInputs(manual_roles = c("Ignore", "Pot"))
    res <<- grepl(TR$en$trt_manual_no_trt, html(output$treatment_panel), fixed = TRUE)
  })
  ok && res
})
test("segnalazioni: il link porta alle issue del repository", {
  res <- FALSE
  testServer(server, res <<- grepl("github.com/Stramon1um/CleanRhizo/issues", html(output$app_credits), fixed = TRUE))
  res
})
test("ogni testo tradotto è usato nel codice", {
  app <- paste(code, collapse = "\n")
  all(vapply(names(TR$en), function(k) grepl(paste0("\\$", k, "\\b"), app), TRUE))
})

# ── Separatore CSV ───────────────────────────────────────────────────────────
test("separatore CSV: punto e virgola predefinito, virgola a scelta, virgolette dove serve", {
  res <- FALSE
  testServer(server, {
    session$setInputs(file_in = upload(write_ids("A_1")))
    p <- html(output$step3_panel)
    ok <- csv_sep() == ";" && grepl('seg-btn active" onclick="setCsvSep(this, &#39;semicolon&#39;);"', p, fixed = TRUE)
    session$setInputs(csv_sep = "comma")
    res <<- ok && csv_sep() == ","
  })
  res && identical(df_to_csv_string(data.frame(a = c("x,y", "z"), b = c("1;2", "3")), sep = ","), 'a,b\n"x,y",1;2\nz,3')
})
test("CSV con ';': virgola decimale solo nei numeri, identificativi invariati; con ',' il punto", {
  d <- data.frame(SampleId = "1.2", treatment = "0.5", pot = "1", `Length(cm)` = "104.750", Note = "v1.2",
                  value = "1.5e-05", check.names = FALSE, stringsAsFactors = FALSE)
  ex <- parse_winrhizo(example)
  ex$treatment <- extract_treatment(ex$SampleId, 2)
  ex$pot <- extract_replicate_levels(ex$SampleId, 2)[[1]]
  identical(df_to_csv_string(d), "SampleId;treatment;pot;Length(cm);Note;value\n1.2;0.5;1;104,750;v1.2;1,5e-05") &&
    identical(df_to_csv_string(d, sep = ","), "SampleId,treatment,pot,Length(cm),Note,value\n1.2,0.5,1,104.750,v1.2,1.5e-05") &&
    grepl("Length(cm);CTRL;3;108,75;", df_to_csv_string(format_summary(summary_table(ex, "Length(cm)"))), fixed = TRUE)
})
test("download: CSV con BOM UTF-8 per Excel, tutti i file da Blob", {
  js <- paste(readLines(qmd, encoding = "UTF-8"), collapse = "\n")
  grepl("new Blob(['\\\\uFEFF' + msg.content]", js, fixed = TRUE) && !grepl("'data:' + msg.mime", js, fixed = TRUE)
})
test("preferenze: salvate solo nel browser, protette da try/catch", {
  js <- paste(readLines(qmd, encoding = "UTF-8"), collapse = "\n")
  grepl("try { return JSON.parse(window.localStorage.getItem(PREF_KEY))", js, fixed = TRUE) &&
    all(vapply(c("'lang'", "'scheme'", "'palette'", "'csv_sep'"), function(k) grepl(paste0("savePref(", k), js, fixed = TRUE), TRUE))
})

cat(sprintf("\n%d superati, %d falliti\n", n_pass, length(failed)))
if (length(failed)) quit(status = 1, save = "no")
