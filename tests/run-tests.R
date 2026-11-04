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
test("esempio: 12 campioni, sub-header scartati", nrow(d) == 12 && !any(d$SampleId %in% c("COLOR", "LINK", "DEV", "AXIS")))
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
    draw_bar_chart(wide, "L", show_jitter = TRUE); dev.off()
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
real_draw <- draw_bar_chart
draw_bar_chart <- function(df, params, ...) { captured <<- df; real_draw(df, params, ...) }

test("esempio: dal caricamento al grafico, long", {
  res <- FALSE
  testServer(server, {
    session$setInputs(file_in = upload(example))
    session$setInputs(sampleid_scheme = 2, clean_btn = 1)
    session$setInputs(trt_btn = 1)
    session$setInputs(pivot_long = TRUE, pivot_btn = 1)
    session$setInputs(chart_btn = 1)
    a <- compute_mean_se(collapse_to_unit(captured, "Length(cm)"), "Length(cm)")
    res <<- nrow(rv$df_final) == 12 * 7 && !is.null(rv$chart_png_b64) && all(a$n == 3)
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
  draw_bar_chart <<- function(...) stop("boom")
  on.exit(draw_bar_chart <<- real_draw)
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

cat(sprintf("\n%d superati, %d falliti\n", n_pass, length(failed)))
if (length(failed)) quit(status = 1, save = "no")
