# Builds StorySpine.pptx in the repo root from StorySpine.html, through
# extract.js, so the PowerPoint copy has the same slides, order, timings and
# teacher notes as the web deck. Needs PowerPoint on Windows and node.
#
#   powershell -ExecutionPolicy Bypass -File tools/story-spine-pptx/build.ps1
#
# In Slide Show each timed slide moves on by itself after its minutes, with a
# soft gong on the way in (a bell made here from decaying sine partials, saved
# as a WAV and embedded as the transition sound). A bar under the minutes
# shrinks over the slide's time (exit Wipe animations that start with the
# slide). The first slide waits for a click. Teacher notes go into the
# speaker notes. The saved file has its author fields emptied and a
# description naming this script: rebuild it, never edit it by hand.
$ErrorActionPreference = "Stop"
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
$root = Resolve-Path (Join-Path $here "..\..")
$target = [string](Join-Path $root "StorySpine.pptx")
$spec = (& node (Join-Path $here "extract.js")) -join "" | ConvertFrom-Json
if(-not $spec){ throw "extract.js gave no slides" }

function RGB([string]$hex){ $r=[Convert]::ToInt32($hex.Substring(0,2),16); $g=[Convert]::ToInt32($hex.Substring(2,2),16); $b=[Convert]::ToInt32($hex.Substring(4,2),16); return $r + 256*$g + 65536*$b }
$C = @{ head=(RGB "8C072D"); ink=(RGB "212121"); grey=(RGB "6B6B6B"); light=(RGB "888888"); line=(RGB "E6D8DA"); tint=(RGB "F7F0F1"); white=(RGB "FFFFFF") }
$FONT = "Aptos"

# ---------------------------------------------------------------- the gong
# 22 050 Hz, 16-bit mono, 3.5 s: the same partials as the web deck, quiet.
$wavDir = Join-Path $env:TEMP "story-spine-$PID"; New-Item -ItemType Directory -Force $wavDir | Out-Null
$wav = [string](Join-Path $wavDir "gong.wav")
$rate = 22050; $n = [int]($rate * 3.5); $f = 330.0
$parts = @( @(0.5,0.25,3.2), @(1,1,4.0), @(2,0.4,2.6), @(2.76,0.28,1.8), @(5.4,0.1,1.0) )
$samples = New-Object double[] $n; $peak = 0.0
for($i = 0; $i -lt $n; $i++){
  $t = $i / $rate; $v = 0.0
  foreach($p in $parts){
    $att = [Math]::Min(1.0, $t / 0.012)
    $v += $p[1] * $att * [Math]::Exp(-6.9 * $t / $p[2]) * [Math]::Sin(2 * [Math]::PI * $f * $p[0] * $t)
  }
  $samples[$i] = $v; if([Math]::Abs($v) -gt $peak){ $peak = [Math]::Abs($v) }
}
$ms = New-Object IO.MemoryStream; $bw = New-Object IO.BinaryWriter($ms)
$bw.Write([Text.Encoding]::ASCII.GetBytes("RIFF")); $bw.Write([int](36 + $n * 2)); $bw.Write([Text.Encoding]::ASCII.GetBytes("WAVEfmt "))
$bw.Write([int]16); $bw.Write([int16]1); $bw.Write([int16]1); $bw.Write([int]$rate); $bw.Write([int]($rate * 2)); $bw.Write([int16]2); $bw.Write([int16]16)
$bw.Write([Text.Encoding]::ASCII.GetBytes("data")); $bw.Write([int]($n * 2))
$gain = 0.3 * 32767 / $peak   # quiet: the loudest moment is 30% of full scale
for($i = 0; $i -lt $n; $i++){ $bw.Write([int16][Math]::Round($samples[$i] * $gain)) }
$bw.Flush(); [IO.File]::WriteAllBytes($wav, $ms.ToArray()); $bw.Close()

# ---------------------------------------------------------------- helpers
# A text box of paragraphs; each paragraph is @{ runs=@(@{t; bold; italic; color}); size; before; align }.
function Pg($runs, $size, $extra){ $p = @{ runs=@($runs); size=$size; before=0; align=1 }; if($extra){ foreach($k in $extra.Keys){ $p[$k]=$extra[$k] } }; return $p }
function Rn($t, $o){ $r = @{ t=[string]$t }; if($o){ foreach($k in $o.Keys){ $r[$k]=$o[$k] } }; return $r }
function TextBox($slide, $l, $t, $w, $h, $paras, $shrink){
  $tb = $slide.Shapes.AddTextbox(1, $l, $t, $w, $h)
  $tf = $tb.TextFrame; $tf.WordWrap = -1
  $tf.MarginLeft = 0; $tf.MarginRight = 0; $tf.MarginTop = 0; $tf.MarginBottom = 0
  $tr = $tf.TextRange
  $tr.Text = ($paras | ForEach-Object { ($_.runs | ForEach-Object { $_.t }) -join "" }) -join "`r"
  $tr.Font.Name = $FONT; $tr.Font.Color.RGB = $C.ink; $tr.Font.Bold = 0; $tr.Font.Italic = 0
  $pos = 1
  for($i = 0; $i -lt $paras.Count; $i++){
    $p = $paras[$i]; $pr = $tr.Paragraphs($i + 1)
    $pr.Font.Size = $p.size; $pr.ParagraphFormat.SpaceBefore = $p.before; $pr.ParagraphFormat.Alignment = $p.align
    foreach($r in $p.runs){
      $len = $r.t.Length
      if($len -gt 0){
        $cr = $tr.Characters($pos, $len)
        if($r.color){ $cr.Font.Color.RGB = $r.color }
        if($r.bold){ $cr.Font.Bold = -1 }
        if($r.italic){ $cr.Font.Italic = -1 }
      }
      $pos += $len
    }
    $pos += 1
  }
  if($shrink){ $tb.TextFrame2.AutoSize = 2 } else { $tb.TextFrame2.AutoSize = 0 }
  $tb.Height = $h
  return $tb
}
# An exit wipe on a shape that starts with the slide (after previous) and lasts $dur
# seconds. Setting Exit or Direction can replace the effect, so it is fetched again
# before each change. Returns the duration PowerPoint kept.
function Wipe($slide, $shape, $dur){
  $seq = $slide.TimeLine.MainSequence
  [void]$seq.AddEffect($shape, 22, 0, 3)
  $e = $seq.Item($seq.Count); $e.Exit = -1
  $e = $seq.Item($seq.Count); try { $e.EffectParameters.Direction = 4 } catch {}
  $e = $seq.Item($seq.Count); $e.Timing.Duration = $dur
  $e = $seq.Item($seq.Count); return [double]$e.Timing.Duration
}
function Rect($slide, $l, $t, $w, $h, $fill){
  $r = $slide.Shapes.AddShape(1, $l, $t, $w, $h); $r.Line.Visible = 0; $r.Fill.ForeColor.RGB = $fill; return $r
}

# ---------------------------------------------------------------- build
$ppt = New-Object -ComObject PowerPoint.Application
$pres = $ppt.Presentations.Add(0)   # no window: the teacher's own copies stay as they are
$pres.PageSetup.SlideWidth = 960; $pres.PageSetup.SlideHeight = 540
$L = 54; $SIDEX = 702; $SIDEW = 210; $BODYW = $SIDEX - 30 - $L; $TOP = 92; $BOTTOM = 505
$wipeNote = ""
try {
$idx = 0
foreach($st in $spec.slides){
  $idx++
  $s = $pres.Slides.Add($idx, 12)
  $s.FollowMasterBackground = 0; $s.Background.Fill.Solid(); $s.Background.Fill.ForeColor.RGB = $C.white
  [void](TextBox $s $L 18 ($SIDEX - $L) 34 @( (Pg @(Rn $st.h @{ bold=$true; color=$C.head }) 24) ) $true)
  if($st.sub){ [void](TextBox $s $L 54 ($SIDEX - $L) 24 @( (Pg @(Rn $st.sub @{ italic=$true; color=$C.grey }) 17) ) $false) }
  if($st.foot){ [void](TextBox $s $L 512 800 18 @( (Pg @(Rn $st.foot @{ italic=$true; color=$C.grey }) 10) ) $false) }

  switch($st.kind){
    "start" {
      $paras = @(); foreach($p in $st.plan){ $paras += (Pg @( (Rn ($p[0] + "    ")), (Rn ("" + $p[1] + " min") @{ color=$C.grey }) ) 24 @{ before=4 }) }
      [void](TextBox $s $L 120 600 220 $paras $false)
      $b = Rect $s $L 380 300 64 $C.head
      $b.TextFrame.TextRange.Text = "Click to start"; $b.TextFrame.TextRange.Font.Name = $FONT
      $b.TextFrame.TextRange.Font.Size = 28; $b.TextFrame.TextRange.Font.Bold = -1; $b.TextFrame.TextRange.Font.Color.RGB = $C.white
    }
    { $_ -in @("warm","share","read","finish") } {
      $paras = @( (Pg @(Rn $st.big @{ bold=$true; color=$C.head }) 60) )
      if($st.who){ $paras += (Pg @( (Rn $st.who @{ bold=$true; color=$C.head }), (Rn " speaks") ) 28 @{ before=14 }) }
      $paras += (Pg @(Rn $st.what) 24 @{ before=10 })
      [void](TextBox $s $L 150 $BODYW 300 $paras $true)
    }
    "write" {
      $paras = @( (Pg @(Rn $st.pass @{ bold=$true; color=$C.head }) 24), (Pg @(Rn $st.big @{ bold=$true; color=$C.head }) 54 @{ before=6 }) )
      if($st.note){ $paras += (Pg @(Rn $st.note @{ italic=$true; color=$C.grey }) 16 @{ before=6 }) }
      $paras += (Pg @(Rn $st.what) 24 @{ before=10 })
      [void](TextBox $s $L 120 $BODYW 220 $paras $true)
      $ln = $s.Shapes.AddLine(($L + 2), 350, ($L + 2), 440); $ln.Line.ForeColor.RGB = $C.line; $ln.Line.Weight = 4
      [void](TextBox $s ($L + 16) 350 ($BODYW - 16) 92 @( (Pg @( (Rn ($st.model[0] + "  ") @{ bold=$true }), (Rn $st.model[1] @{ italic=$true }) ) 17) ) $true)
    }
    { $_ -in @("reveal","example") } {
      $paras = @(); $j = 0
      foreach($pair in $st.list){ $j++; $paras += (Pg @( (Rn ("" + $j + "   ") @{ bold=$true; color=$C.light }), (Rn $pair[0] @{ bold=$true; color=$C.head }), (Rn $pair[1]) ) 18 @{ before=6 }) }
      [void](TextBox $s $L $TOP $BODYW ($BOTTOM - $TOP) $paras $true)
    }
    "compare" {
      $rows = $st.table.Count
      $tb = $s.Shapes.AddTable($rows, 3, $L, $TOP, $BODYW + 10, 380)
      $tab = $tb.Table
      $tab.Columns(1).Width = 110; $tab.Columns(2).Width = ($BODYW + 10 - 110) / 2; $tab.Columns(3).Width = ($BODYW + 10 - 110) / 2
      for($r = 1; $r -le $rows; $r++){
        for($cc = 1; $cc -le 3; $cc++){
          $cell = $tab.Cell($r, $cc)
          $cell.Shape.Fill.ForeColor.RGB = $(if($r -eq 1 -or $cc -eq 1){ $C.tint } else { $C.white })
          $x = $cell.Shape.TextFrame; $x.MarginLeft = 4; $x.MarginRight = 4; $x.MarginTop = 2; $x.MarginBottom = 2
          $x.TextRange.Text = [string]$st.table[$r-1][$cc-1]
          $x.TextRange.Font.Name = $FONT; $x.TextRange.Font.Size = 10.5
          $x.TextRange.Font.Color.RGB = $(if($r -eq 1 -or $cc -eq 1){ $C.head } else { $C.ink })
          $x.TextRange.Font.Bold = $(if($r -eq 1 -or $cc -eq 1){ -1 } else { 0 })
          foreach($side in 1..4){ $bd = $cell.Borders($side); $bd.ForeColor.RGB = $C.line; $bd.Weight = 0.75 }
        }
      }
    }
  }

  if($st.kind -ne "start"){
    # The minutes, and a bar that shrinks over the slide's time.
    [void](TextBox $s $SIDEX 100 $SIDEW 50 @( (Pg @(Rn ("" + $st.mins + " min") @{ bold=$true; color=$C.light }) 40 @{ align=2 }) ) $false)
    $track = Rect $s $SIDEX 160 $SIDEW 8 $C.line
    $secs = [double]($st.mins * 60)
    # One wipe if PowerPoint accepts the whole time as one duration; otherwise
    # the bar is cut into equal pieces that wipe one after another, right to left.
    $probe = Rect $s $SIDEX 160 $SIDEW 8 $C.head
    $got = Wipe $s $probe $secs
    if([Math]::Abs($got - $secs) -gt 0.01){
      $seq = $s.TimeLine.MainSequence; $seq.Item($seq.Count).Delete(); $probe.Delete()
      $k = [int][Math]::Ceiling($secs / 59.0)
      $pw = $SIDEW / $k
      for($j = $k - 1; $j -ge 0; $j--){
        $piece = Rect $s ($SIDEX + $j * $pw) 160 $pw 8 $C.head
        [void](Wipe $s $piece ($secs / $k))
      }
      $wipeNote = "split"
    }
    # The side column: the steps in this part, with their minutes.
    $paras = @()
    foreach($it in $st.side){
      if($it.state -eq "now"){ $paras += (Pg @( (Rn ("" + $it.t + "   ") @{ bold=$true; color=$C.head }), (Rn $it.m @{ bold=$true; color=$C.head }) ) 18 @{ before=6 }) }
      elseif($it.state -eq "done"){ $paras += (Pg @( (Rn ([string][char]0x2713 + " " + $it.t + "   ") @{ color=$C.light }), (Rn $it.m @{ color=$C.light }) ) 12 @{ before=6 }) }
      else { $paras += (Pg @( (Rn ("" + $it.t + "   ")), (Rn $it.m @{ color=$C.grey }) ) 12 @{ before=6 }) }
    }
    [void](TextBox $s $SIDEX 190 $SIDEW 300 $paras $true)

    $tr = $s.SlideShowTransition
    $tr.AdvanceOnClick = -1; $tr.AdvanceOnTime = -1; $tr.AdvanceTime = $secs
    [void]$tr.SoundEffect.ImportFromFile($wav)
  } else {
    $s.SlideShowTransition.AdvanceOnClick = -1; $s.SlideShowTransition.AdvanceOnTime = 0
  }
  $s.NotesPage.Shapes.Placeholders(2).TextFrame.TextRange.Text = $st.notes
}
$pres.SlideShowSettings.AdvanceMode = 2   # use timings
if(Test-Path $target){ Remove-Item $target -Force }
$pres.SaveAs($target, 24)
}
finally {
  $pres.Close()
  # PowerPoint runs one instance, so this may be the teacher's own. Quit only when nothing else is open in it.
  if($ppt.Presentations.Count -eq 0){ $ppt.Quit() }
  [void][System.Runtime.InteropServices.Marshal]::ReleaseComObject($ppt)
  Remove-Item -Recurse $wavDir -ErrorAction SilentlyContinue
}

# Empty the author fields and say where the file comes from.
Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem
$zip = [System.IO.Compression.ZipFile]::Open($target, "Update")
function Rewrite($entryName, [scriptblock]$fix){
  $e = $zip.GetEntry($entryName); if(-not $e){ return }
  $r = New-Object IO.StreamReader($e.Open()); $x = $r.ReadToEnd(); $r.Close()
  $x = & $fix $x
  $e.Delete(); $n = $zip.CreateEntry($entryName)
  $w = New-Object IO.StreamWriter($n.Open(), (New-Object Text.UTF8Encoding($false))); $w.Write($x); $w.Close()
}
Rewrite "docProps/core.xml" {
  param($x)
  $x = $x -replace '<dc:creator>[^<]*</dc:creator>', '<dc:creator></dc:creator>'
  $x = $x -replace '<cp:lastModifiedBy>[^<]*</cp:lastModifiedBy>', '<cp:lastModifiedBy></cp:lastModifiedBy>'
  $x = $x -replace '<dc:title>[^<]*</dc:title>', ''
  $x = $x -replace '<dc:description>[^<]*</dc:description>', ''
  $x = $x -replace '</cp:coreProperties>', "<dc:title>Writing Folio: timed slides</dc:title><dc:description>Generated by tools/story-spine-pptx/build.ps1 from StorySpine.html. Edit the HTML deck and rebuild; do not edit this file.</dc:description></cp:coreProperties>"
  return $x
}
Rewrite "docProps/app.xml" {
  param($x)
  $x = $x -replace '<Company>[^<]*</Company>', '<Company></Company>'
  $x = $x -replace '<Manager>[^<]*</Manager>', '<Manager></Manager>'
  return $x
}
$zip.Dispose()
Write-Output "Wrote $target ($($spec.slides.Count) slides; bar wipe: $(if($wipeNote){'split into pieces under 60 s'}else{'one wipe per slide'}))"
