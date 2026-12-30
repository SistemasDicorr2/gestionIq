<!-- src/views/admin/ConciliacionTransferenciasView.vue -->
<template>
  <div class="w-full max-w-[1540px] mx-auto p-4 sm:p-6 lg:p-8 space-y-6 bg-slate-50/40 dark:bg-slate-950/40 min-h-screen text-slate-900 dark:text-slate-100 font-sans selection:bg-indigo-500 selection:text-white">
    
    <!-- ENCABEZADO RESPONSIVO CON JERARQUÍA PREMIUM Y SELECTOR DE PESTAÑAS -->
    <header class="bg-white dark:bg-slate-900 p-4 sm:p-5 lg:p-6 rounded-3xl border border-slate-200/80 dark:border-slate-800 shadow-sm flex flex-col lg:flex-row lg:items-center lg:justify-between gap-4">
      <div class="space-y-1">
        <div class="flex items-center gap-2.5 flex-wrap">
          <AnimatedBadge variant="indigo" size="xs">
            <Sparkles class="w-3 h-3 text-indigo-500 mr-0.5" /> ADMINISTRACIÓN
          </AnimatedBadge>
          <span class="text-xs sm:text-sm text-slate-500 dark:text-slate-400 font-semibold">Pagos y Conciliaciones</span>
          
          <!-- Feedback Discreto de Guardado con animación suave -->
          <span v-if="saveStatus === 'saving' && activeMainTab === 'conciliador'" class="inline-flex items-center gap-1.5 text-xs text-amber-600 dark:text-amber-400 font-mono font-bold animate-pulse ml-2">
            <RefreshCw class="w-3.5 h-3.5 animate-spin" /> Guardando borrador...
          </span>
          <span v-else-if="saveStatus === 'saved' && activeMainTab === 'conciliador'" class="inline-flex items-center gap-1.5 text-xs text-slate-500 dark:text-slate-400 font-mono font-medium ml-2">
            <CheckCircle2 class="w-3.5 h-3.5 text-emerald-500" /> Guardado en borrador
          </span>
        </div>

        <h1 class="text-xl sm:text-2xl lg:text-3xl font-black tracking-tight text-slate-900 dark:text-white">
          Conciliación de Transferencias
        </h1>
        <p class="text-xs sm:text-sm text-slate-500 dark:text-slate-400 max-w-2xl">
          Conciliá comprobantes bancarios contra liquidaciones de OSSUM COR.
        </p>
      </div>

      <!-- SELECTOR DE PESTAÑAS Y BOTÓN PRINCIPAL DE ACCIÓN -->
      <div class="flex items-center gap-3 self-stretch lg:self-auto flex-wrap sm:flex-nowrap">
        <!-- Pestañas Estilizadas -->
        <div class="bg-slate-100 dark:bg-slate-800/90 p-1.5 rounded-2xl flex items-center gap-1 w-full sm:w-auto border border-slate-200/80 dark:border-slate-700/80 shadow-inner">
          <button 
            @click="activeMainTab = 'conciliador'"
            :class="[
              'flex-1 sm:flex-initial px-4 py-2 rounded-xl text-xs sm:text-sm font-black transition-all cursor-pointer flex items-center justify-center gap-2',
              activeMainTab === 'conciliador' 
                ? 'bg-white dark:bg-slate-900 text-indigo-600 dark:text-indigo-400 shadow-sm' 
                : 'text-slate-600 dark:text-slate-400 hover:text-slate-900 dark:hover:text-white'
            ]"
          >
            <Sparkles class="w-4 h-4 text-indigo-500 shrink-0" />
            <span>Conciliador Activo</span>
          </button>
          
          <button 
            @click="switchToHistorialTab"
            :class="[
              'flex-1 sm:flex-initial px-4 py-2 rounded-xl text-xs sm:text-sm font-black transition-all cursor-pointer flex items-center justify-center gap-2',
              activeMainTab === 'historial' 
                ? 'bg-white dark:bg-slate-900 text-indigo-600 dark:text-indigo-400 shadow-sm' 
                : 'text-slate-600 dark:text-slate-400 hover:text-slate-900 dark:hover:text-white'
            ]"
          >
            <History class="w-4 h-4 text-slate-500 shrink-0" />
            <span>Historial Efectuados</span>
            <span v-if="historialConciliaciones.length > 0" class="text-[11px] px-2 py-0.5 rounded-full bg-indigo-100 text-indigo-800 dark:bg-indigo-950 dark:text-indigo-300 font-mono font-bold">
              {{ historialConciliaciones.length }}
            </span>
          </button>

          <button
            @click="switchToOssumTab"
            :class="[
              'flex-1 sm:flex-initial px-4 py-2 rounded-xl text-xs sm:text-sm font-black transition-all cursor-pointer flex items-center justify-center gap-2',
              activeMainTab === 'ossum'
                ? 'bg-white dark:bg-slate-900 text-indigo-600 dark:text-indigo-400 shadow-sm'
                : 'text-slate-600 dark:text-slate-400 hover:text-slate-900 dark:hover:text-white'
            ]"
          >
            <span>Liquidaciones OSSUM</span>
            <span v-if="ossumLiquidaciones.length > 0" class="text-[11px] px-2 py-0.5 rounded-full bg-indigo-100 text-indigo-800 dark:bg-indigo-950 dark:text-indigo-300 font-mono font-bold">
              {{ ossumLiquidaciones.length }}
            </span>
          </button>
        </div>

        <!-- BOTÓN CANÓNICO "+ CARGAR NUEVA CONCILIACIÓN" CON MENÚ DESPLEGABLE -->
        <div v-if="activeMainTab === 'conciliador'" class="relative shrink-0" ref="nuevaConciliacionMenuRef">
          <input type="file" ref="excelInputRef" @change="handleExcelUpload" accept=".xlsx,.xls,.csv,.xlsb,application/vnd.ms-excel,application/vnd.openxmlformats-officedocument.spreadsheetml.sheet,text/csv" class="hidden" />
          <input type="file" ref="fileInputRef" @change="handleFileInputChange" multiple accept="image/*,application/pdf,.xlsx,.xls,.csv" class="hidden" />

          <div class="flex items-center">
            <ShimmerButton 
              variant="primary" 
              size="md" 
              @click="iniciarNuevaConciliacion('comprobantes')" 
              class="rounded-r-none pr-3"
            >
              <Plus class="w-4 h-4 mr-1.5" />
              <span>Cargar Nueva Conciliación</span>
            </ShimmerButton>

            <button 
              @click="isNuevaMenuOpen = !isNuevaMenuOpen" 
              class="px-2.5 py-2 sm:py-2.5 bg-indigo-700 hover:bg-indigo-800 text-white rounded-r-xl cursor-pointer flex items-center justify-center transition-colors border-l border-indigo-500/60"
              title="Opciones de carga"
            >
              <ChevronDown :class="['w-4 h-4 transition-transform duration-200', isNuevaMenuOpen ? 'rotate-180' : '']" />
            </button>
          </div>

          <!-- Desplegable de Opciones de Carga -->
          <Transition name="fade">
            <div 
              v-if="isNuevaMenuOpen" 
              class="absolute right-0 mt-2 w-72 origin-top-right rounded-2xl bg-white dark:bg-slate-900 shadow-2xl ring-1 ring-black/5 z-50 p-2 border border-slate-200 dark:border-slate-800 animate-scale-in"
            >
              <button 
                @click="iniciarNuevaConciliacion('comprobantes')" 
                class="flex items-center gap-3 w-full px-3.5 py-2.5 text-xs rounded-xl text-slate-800 dark:text-slate-100 hover:bg-indigo-50 dark:hover:bg-slate-800/80 transition-colors cursor-pointer font-bold text-left group"
              >
                <div class="w-9 h-9 rounded-xl bg-indigo-50 dark:bg-indigo-950 text-indigo-600 dark:text-indigo-400 flex items-center justify-center shrink-0 group-hover:scale-105 transition-transform">
                  <FileText class="w-5 h-5" />
                </div>
                <div>
                  <div class="font-extrabold text-slate-900 dark:text-white text-xs sm:text-sm">Comprobantes de Pago</div>
                  <div class="text-[11px] text-slate-500 dark:text-slate-400 font-normal">Subir PDFs o fotos de transferencias</div>
                </div>
              </button>

              <button 
                @click="openOssumLoteSelector(); isNuevaMenuOpen = false" 
                class="flex items-center gap-3 w-full px-3.5 py-2.5 text-xs rounded-xl text-slate-800 dark:text-slate-100 hover:bg-indigo-50 dark:hover:bg-slate-800/80 transition-colors cursor-pointer font-bold text-left mt-1 group"
              >
                <div class="w-9 h-9 rounded-xl bg-indigo-50 dark:bg-indigo-950 text-indigo-600 dark:text-indigo-400 flex items-center justify-center shrink-0 group-hover:scale-105 transition-transform font-black text-xs">
                  LG
                </div>
                <div>
                  <div class="font-extrabold text-slate-900 dark:text-white text-xs sm:text-sm">Liquidación General OSSUM</div>
                  <div class="text-[11px] text-slate-500 dark:text-slate-400 font-normal">Importar LG- (Médicos + Instrumentadores)</div>
                </div>
              </button>

              <button 
                @click="iniciarNuevaConciliacion('excel')" 
                class="flex items-center gap-3 w-full px-3.5 py-2.5 text-xs rounded-xl text-slate-800 dark:text-slate-100 hover:bg-emerald-50 dark:hover:bg-slate-800/80 transition-colors cursor-pointer font-bold text-left mt-1 group"
              >
                <div class="w-9 h-9 rounded-xl bg-emerald-50 dark:bg-emerald-950 text-emerald-600 dark:text-emerald-400 flex items-center justify-center shrink-0 group-hover:scale-105 transition-transform">
                  <FileSpreadsheet class="w-5 h-5" />
                </div>
                <div>
                  <div class="font-extrabold text-slate-900 dark:text-white text-xs sm:text-sm">Planilla ERP / Libro Mayor</div>
                  <div class="text-[11px] text-slate-500 dark:text-slate-400 font-normal">Subir archivo Excel (.xlsx / .csv)</div>
                </div>
              </button>
            </div>
          </Transition>
        </div>
      </div>
    </header>

    <!-- PESTAÑA 1: CONCILIADOR ACTIVO -->
    <div v-if="activeMainTab === 'conciliador'" class="space-y-6">
      
      <!-- BANNER DE BORRADOR RECUPERABLE (GLOW CARD) -->
      <Transition name="fade-slide">
        <GlowCard 
          v-if="hasPendingDraftBanner && !isDraftRestored" 
          glowColor="indigo" 
          padding="sm"
          class="border-2 border-indigo-200 dark:border-indigo-800 bg-gradient-to-r from-indigo-50/80 via-white to-indigo-50/40 dark:from-indigo-955/40 dark:via-slate-900 dark:to-indigo-955/20"
        >
          <div class="flex flex-col sm:flex-row sm:items-center justify-between gap-3 px-2 py-1">
            <div class="flex items-center gap-3.5">
              <div class="w-10 h-10 rounded-2xl bg-indigo-600 text-white flex items-center justify-center font-bold text-base shrink-0 shadow-md shadow-indigo-500/20">
                <FolderClock class="w-5 h-5" />
              </div>
              <div>
                <div class="flex items-center gap-2">
                  <h3 class="text-xs sm:text-sm font-extrabold text-slate-900 dark:text-white">
                    Borrador guardado del {{ pendingDraftDate }}
                  </h3>
                  <span class="px-2 py-0.5 rounded-full text-[11px] font-bold bg-indigo-100 text-indigo-800 dark:bg-indigo-950 dark:text-indigo-300">
                    {{ pendingDraftFilesCount }} comprobantes
                  </span>
                </div>
                <p class="text-[11px] text-slate-500 dark:text-slate-400 mt-0.5">
                  Podés retomarlo o iniciar una conciliación nueva.
                </p>
              </div>
            </div>

            <div class="flex items-center gap-2 self-end sm:self-auto shrink-0">
              <ShimmerButton 
                variant="primary" 
                size="sm"
                @click="restoreDraft"
              >
                <span>Continuar Borrador</span>
                <ArrowRight class="w-3.5 h-3.5 ml-1" />
              </ShimmerButton>

              <ShimmerButton 
                variant="glass" 
                size="sm"
                @click="discardDraft"
              >
                <span>Iniciar Nueva</span>
              </ShimmerButton>
            </div>
          </div>
        </GlowCard>
      </Transition>

      <!-- RESUMEN FINAL DE CIERRE DE LOTE -->
      <Transition name="fade-slide">
        <section v-if="allFilesConfirmed" class="p-6 sm:p-8 rounded-3xl bg-gradient-to-br from-emerald-600 via-teal-600 to-teal-800 text-white shadow-xl space-y-5">
          <div class="flex flex-col sm:flex-row sm:items-center justify-between gap-4">
            <div class="space-y-1">
              <span class="px-3 py-1 rounded-full text-[11px] font-black uppercase tracking-wider bg-white/20 text-white inline-flex items-center gap-1.5">
                <CheckCircle2 class="w-3.5 h-3.5 text-emerald-200" /> LOTE CONCILIADO EXITOSAMENTE
              </span>
              <h2 class="text-xl sm:text-3xl font-black tracking-tight mt-2">
                Lote conciliado
              </h2>
              <p class="text-xs sm:text-sm text-emerald-100 font-medium">
                Se registraron los comprobantes y se actualizaron las liquidaciones.
              </p>
            </div>

            <div class="flex items-center gap-2.5 flex-wrap">
              <button 
                @click="downloadBatchSummaryPdf" 
                class="px-5 py-3 bg-white text-emerald-900 font-black text-xs sm:text-sm rounded-xl shadow-md hover:bg-emerald-50 transition cursor-pointer flex items-center gap-2 active:scale-95"
              >
                <FileText class="w-4 h-4 text-emerald-700" />
                <span>Descargar Resumen PDF</span>
              </button>
              <button 
                @click="clearAllFiles" 
                class="px-5 py-3 bg-emerald-900/40 hover:bg-emerald-900/60 text-white font-bold text-xs sm:text-sm rounded-xl border border-white/20 transition cursor-pointer flex items-center gap-2"
              >
                <Sparkles class="w-4 h-4 text-emerald-300" />
                <span>Iniciar Nueva Conciliación</span>
              </button>
            </div>
          </div>

          <!-- Métrica de Lote -->
          <div class="grid grid-cols-2 sm:grid-cols-4 gap-4 pt-3 border-t border-white/20 font-mono">
            <div>
              <span class="text-[11px] text-emerald-200 block font-bold uppercase">Comprobantes</span>
              <span class="text-lg sm:text-2xl font-black">{{ files.length }}</span>
            </div>
            <div>
              <span class="text-[11px] text-emerald-200 block font-bold uppercase">Monto Total Procesado</span>
              <span class="text-lg sm:text-2xl font-black">${{ formatNumber(batchTotalMonto) }}</span>
            </div>
            <div>
              <span class="text-[11px] text-emerald-200 block font-bold uppercase">Cirugías Saldadas</span>
              <span class="text-lg sm:text-2xl font-black">{{ batchTotalCirugiasCount }}</span>
            </div>
            <div>
              <span class="text-[11px] text-emerald-200 block font-bold uppercase">Saldos Pendientes</span>
              <span class="text-lg sm:text-2xl font-black">${{ formatNumber(batchTotalSaldosPendientes) }}</span>
            </div>
          </div>
        </section>
      </Transition>

      <!-- BANNER INFORMATIVO PLANILLA ERP -->
      <Transition name="fade-slide">
        <GlowCard 
          v-if="libroMayorSummary && !allFilesConfirmed" 
          glowColor="emerald"
          padding="sm"
          class="border border-emerald-300 dark:border-emerald-800 bg-emerald-50/60 dark:bg-emerald-955/20"
        >
          <div class="flex flex-col md:flex-row md:items-center justify-between gap-2 text-xs sm:text-sm px-2">
            <div class="flex items-center gap-2.5">
              <FileSpreadsheet class="w-5 h-5 text-emerald-600 dark:text-emerald-400 shrink-0" />
              <span class="font-bold text-slate-900 dark:text-slate-100">
                Lote activo: <strong class="font-mono text-emerald-800 dark:text-emerald-300 font-black truncate max-w-[220px] inline-block align-bottom">{{ libroMayorFileName }}</strong> ({{ libroMayorSummary.length }} destinatarios)
              </span>
            </div>
            <div class="font-mono text-slate-700 dark:text-slate-300 font-bold">
              Total pendiente: <span class="font-extrabold text-emerald-700 dark:text-emerald-400 text-sm sm:text-base">${{ formatNumber(totalMontoEsperadoERP) }}</span>
            </div>
          </div>
        </GlowCard>
      </Transition>

      <!-- DROPZONE DIRECTA CANÓNICA PARA ARCHIVOS (AMPLIA Y ERGONÓMICA PARA PANTALLAS GRANDES) -->
      <section v-if="!allFilesConfirmed">
        <!-- Dropzone sin archivos -->
        <div 
          v-if="files.length === 0"
          class="relative border-2 border-dashed rounded-3xl p-10 sm:p-14 lg:p-16 text-center transition-all duration-300 cursor-pointer border-slate-300 dark:border-slate-700 bg-white/90 dark:bg-slate-900/90 hover:border-indigo-500 hover:shadow-xl hover:shadow-indigo-500/5 group backdrop-blur-xs"
          :class="{ 'border-indigo-500 bg-indigo-50/50 dark:bg-indigo-950/20 ring-4 ring-indigo-500/10': isDragging }"
          @dragover.prevent="isDragging = true"
          @dragleave.prevent="isDragging = false"
          @drop.prevent="handleFileDrop"
          @click="triggerFileInput"
        >
          <div class="max-w-xl mx-auto space-y-4 pointer-events-none">
            <!-- Icono Central con Efecto Floating & Resplandor -->
            <div class="w-20 h-20 mx-auto rounded-3xl bg-gradient-to-tr from-indigo-500/10 via-indigo-500/20 to-purple-500/10 text-indigo-600 dark:text-indigo-400 border border-indigo-200/80 dark:border-indigo-800 flex items-center justify-center shadow-lg shadow-indigo-500/10 group-hover:scale-110 group-hover:shadow-indigo-500/20 transition-all duration-300">
              <UploadCloud class="w-10 h-10 transition-transform duration-300 group-hover:-translate-y-1" />
            </div>

            <div>
              <h3 class="text-base sm:text-lg lg:text-xl font-black text-slate-900 dark:text-white">
                Conciliación desde Liquidación General OSSUM COR
              </h3>
              <p class="text-xs sm:text-sm text-slate-500 dark:text-slate-400 font-medium mt-1 leading-relaxed">
                Seleccioná la Liquidación General (LG-) sin saldar (incluye Médicos e Instrumentadores) y subí los comprobantes bancarios (.pdf, .jpg, .png).
              </p>
            </div>

            <!-- Botones de Acción dentro del Dropzone -->
            <div class="pt-3 flex flex-wrap items-center justify-center gap-3 pointer-events-auto">
              <!-- Paso 1: Liquidación General OSSUM -->
              <ShimmerButton 
                :variant="libroMayorSummary ? 'glass' : 'emerald'" 
                size="md"
                @click.stop="openOssumLoteSelector"
              >
                <Sparkles class="w-4 h-4 mr-2" :class="libroMayorSummary ? 'text-emerald-600 dark:text-emerald-400' : 'text-white'" />
                <span>{{ libroMayorSummary ? `✓ Lote Activo (${libroMayorSummary.length} destinatarios)` : '1. Seleccionar Liquidación General (LG-)' }}</span>
              </ShimmerButton>

              <!-- Paso 2: Comprobantes -->
              <ShimmerButton 
                variant="primary" 
                size="md"
                @click.stop="triggerFileInput"
              >
                <FolderOpen class="w-4 h-4 mr-2" />
                <span>2. Seleccionar Comprobantes</span>
              </ShimmerButton>
            </div>

            <!-- Badges de Formatos -->
            <div class="pt-4 flex items-center justify-center gap-2 text-[11px] text-slate-500 dark:text-slate-400 font-mono font-medium flex-wrap">
              <span class="px-2.5 py-0.5 rounded-md bg-emerald-50 dark:bg-emerald-955/60 text-emerald-800 dark:text-emerald-300 border border-emerald-200 dark:border-emerald-800 font-bold">
                Planilla: XLSX / CSV
              </span>
              <span class="text-slate-300 dark:text-slate-700">·</span>
              <span class="px-2.5 py-0.5 rounded-md bg-indigo-50 dark:bg-indigo-955/60 text-indigo-800 dark:text-indigo-300 border border-indigo-200 dark:border-indigo-800 font-bold">
                Comprobantes: PDF / JPG / PNG
              </span>
            </div>
          </div>
        </div>

        <!-- Barra cuando ya hay archivos cargados -->
        <div v-else class="border border-slate-200 dark:border-slate-800 rounded-2xl p-3 sm:p-4 bg-white dark:bg-slate-900 flex flex-col sm:flex-row items-start sm:items-center justify-between gap-3 text-xs sm:text-sm shadow-2xs">
          <div class="flex items-center gap-2.5 text-slate-700 dark:text-slate-300 font-bold">
            <Paperclip class="w-4 h-4 text-indigo-500 shrink-0" />
            <span>Arrastrá más comprobantes o añadí nuevos archivos al lote actual.</span>
          </div>
          <div class="flex items-center gap-2 w-full sm:w-auto">
            <ShimmerButton variant="primary" size="sm" @click="triggerFileInput">
              <Plus class="w-3.5 h-3.5 mr-1" /> Añadir comprobantes
            </ShimmerButton>
            <ShimmerButton :variant="libroMayorSummary ? 'glass' : 'emerald'" size="sm" @click="excelInputRef?.click()">
              <FileSpreadsheet class="w-3.5 h-3.5 mr-1" :class="libroMayorSummary ? 'text-emerald-600' : 'text-white'" />
              <span>{{ libroMayorSummary ? 'Planilla ERP ✓' : 'Cargar Planilla ERP' }}</span>
            </ShimmerButton>
          </div>
        </div>
      </section>



      <!-- PANEL VISOR SLIM EN VIVO DE MÉTRICAS Y PROGRESO -->
      <section v-if="files.length > 0 && !allFilesConfirmed" class="mb-3 bg-white dark:bg-slate-900 border border-slate-200 dark:border-slate-800 rounded-2xl p-3 shadow-2xs">
        <div class="flex flex-col md:flex-row md:items-center justify-between gap-3 text-xs">
          <!-- Métricas Numéricas Ultracompactas (1 fila) -->
          <div class="flex items-center gap-3.5 flex-wrap font-mono">
            <div class="flex items-center gap-1.5">
              <span class="text-[10px] text-slate-500 dark:text-slate-400 font-extrabold uppercase tracking-wider">Comprobantes:</span>
              <span class="font-black text-slate-900 dark:text-white text-xs">{{ files.length }}</span>
              <span class="text-[10px] text-emerald-600 dark:text-emerald-400 font-bold">({{ batchTotalCirugiasCount }} CX)</span>
            </div>

            <span class="text-slate-300 dark:text-slate-700 hidden sm:inline">|</span>

            <div class="flex items-center gap-1.5">
              <span class="text-[10px] text-slate-500 dark:text-slate-400 font-extrabold uppercase tracking-wider">Total Lote:</span>
              <span class="font-black text-indigo-700 dark:text-indigo-300 text-xs">${{ formatNumber(batchTotalMonto) }}</span>
            </div>

            <span class="text-slate-300 dark:text-slate-700 hidden sm:inline">|</span>

            <div class="flex items-center gap-1.5">
              <span class="text-[10px] text-slate-500 dark:text-slate-400 font-extrabold uppercase tracking-wider">Imputado:</span>
              <span class="font-black text-purple-700 dark:text-purple-300 text-xs">${{ formatNumber(batchTotalImputado) }}</span>
            </div>

            <span class="text-slate-300 dark:text-slate-700 hidden sm:inline">|</span>

            <div class="flex items-center gap-1.5">
              <span class="text-[10px] text-slate-500 dark:text-slate-400 font-extrabold uppercase tracking-wider">Pendiente:</span>
              <span :class="['font-black text-xs', batchTotalSaldosPendientes === 0 ? 'text-emerald-700 dark:text-emerald-300' : 'text-amber-700 dark:text-amber-300']">
                ${{ formatNumber(batchTotalSaldosPendientes) }}
              </span>
            </div>
          </div>

          <!-- Barra de Progreso Slim (%) -->
          <div class="flex items-center gap-2.5 shrink-0 min-w-[200px] w-full md:w-auto">
            <div class="grow bg-slate-100 dark:bg-slate-800 rounded-full h-2 overflow-hidden border border-slate-200 dark:border-slate-700 shadow-inner">
              <div 
                class="bg-gradient-to-r from-indigo-500 via-purple-500 to-emerald-500 h-full transition-all duration-300 rounded-full"
                :style="{ width: `${batchProgressPercentage}%` }"
              ></div>
            </div>
            <span class="font-mono font-black text-xs text-indigo-700 dark:text-indigo-300 min-w-[36px] text-right">
              {{ batchProgressPercentage }}%
            </span>
          </div>
        </div>
      </section>

      <!-- TABLA PRINCIPAL DE COMPROBANTES CON BOTÓN DE CONCILIACIÓN AUTOMÁTICA EN LOTE -->
      <section v-if="files.length > 0" class="mb-6 bg-white dark:bg-slate-900 rounded-2xl border border-slate-200 dark:border-slate-800 shadow-sm overflow-hidden">
        
        <!-- Resumen y Acción de Lote en Cabecera de Tabla con Segmentación -->
        <div class="p-3 border-b border-slate-200 dark:border-slate-800 flex items-center justify-between flex-wrap gap-2 bg-slate-100/70 dark:bg-slate-800/60">
          <div class="flex items-center gap-2 flex-wrap">
            <h2 class="text-xs font-black text-slate-900 dark:text-white uppercase tracking-wide">
              Comprobantes ({{ files.length }})
            </h2>

            <!-- Segmentación y Filtros por Estado del Lote -->
            <div class="flex items-center gap-1 p-0.5 bg-white dark:bg-slate-900 rounded-xl border border-slate-200 dark:border-slate-700 text-[11px] font-extrabold shadow-2xs">
              <button 
                type="button"
                @click="currentBatchFilter = 'todos'"
                :class="['px-2.5 py-1 rounded-lg transition-all cursor-pointer', currentBatchFilter === 'todos' ? 'bg-slate-900 text-white dark:bg-white dark:text-slate-900 shadow-xs' : 'text-slate-600 dark:text-slate-400 hover:text-slate-900']"
              >
                Todos ({{ files.length }})
              </button>
              <button 
                type="button"
                @click="currentBatchFilter = 'listos'"
                :class="['px-2.5 py-1 rounded-lg transition-all cursor-pointer flex items-center gap-1', currentBatchFilter === 'listos' ? 'bg-emerald-600 text-white shadow-xs' : 'text-emerald-700 dark:text-emerald-400 hover:bg-emerald-50 dark:hover:bg-emerald-950/40']"
              >
                <span>🟢 Listos 100%</span>
                <span class="px-1.5 py-0.2 rounded-full bg-white/20 text-[10px] font-black">{{ readyFilesCount }}</span>
              </button>
              <button 
                type="button"
                @click="currentBatchFilter = 'parciales'"
                :class="['px-2.5 py-1 rounded-lg transition-all cursor-pointer flex items-center gap-1', currentBatchFilter === 'parciales' ? 'bg-indigo-600 text-white shadow-xs' : 'text-indigo-700 dark:text-indigo-400 hover:bg-indigo-50 dark:hover:bg-indigo-950/40']"
              >
                <span>🟡 Con saldo</span>
                <span class="px-1.5 py-0.2 rounded-full bg-white/20 text-[10px] font-black">{{ partialFilesCount }}</span>
              </button>
              <button 
                type="button"
                @click="currentBatchFilter = 'atencion'"
                :class="['px-2.5 py-1 rounded-lg transition-all cursor-pointer flex items-center gap-1', currentBatchFilter === 'atencion' ? 'bg-amber-600 text-white shadow-xs' : 'text-amber-700 dark:text-amber-400 hover:bg-amber-50 dark:hover:bg-amber-950/40']"
              >
                <span>🔴 Atención</span>
                <span class="px-1.5 py-0.2 rounded-full bg-white/20 text-[10px] font-black">{{ attentionFilesCount }}</span>
              </button>
            </div>
          </div>

          <!-- BOTÓN DE CONCILIAR AUTOMÁTICOS EN LOTE -->
          <div class="flex items-center gap-2">
            <button 
              v-if="autoReadyFiles.length > 0"
              @click="confirmarLoteAutomatico"
              :disabled="isSubmitting"
              class="px-3 py-1.5 bg-gradient-to-r from-emerald-600 to-teal-600 hover:from-emerald-700 hover:to-teal-700 text-white font-black text-xs rounded-xl shadow-xs transition cursor-pointer flex items-center gap-1.5 active:scale-95"
            >
              <span>⚡ Conciliar {{ autoReadyFiles.length }} automáticos listos</span>
            </button>

            <button @click="clearAllFiles" class="text-xs text-slate-500 hover:text-slate-800 dark:hover:text-slate-100 font-extrabold cursor-pointer ml-2">
              Limpiar lista
            </button>
          </div>
        </div>

        <!-- VISTA ESCRITORIO -->
        <div class="hidden sm:block w-full">
          <table class="w-full table-fixed text-left border-collapse text-xs">
            <thead>
              <tr class="bg-slate-100 dark:bg-slate-800/80 text-slate-800 dark:text-slate-200 font-extrabold uppercase tracking-wider text-[10px] border-b-2 border-slate-300 dark:border-slate-700">
                <th class="px-3 py-2.5 w-[22%]">Comprobante / Archivo</th>
                <th class="px-3 py-2.5 w-[24%]">Destinatario Detectado</th>
                <th class="px-3 py-2.5 w-[16%] text-right">Monto Transferido</th>
                <th class="px-3 py-2.5 w-[23%]">Instrumentador Asignado</th>
                <th class="px-3 py-2.5 w-[15%] text-right pr-3">Acción / Estado</th>
              </tr>
            </thead>
            <tbody class="divide-y divide-slate-200 dark:divide-slate-800">
              <tr 
                v-for="item in filteredBatchFiles" 
                :key="item.id"
                :class="[
                  'transition-colors duration-150',
                  activeFileId === item.id 
                    ? 'bg-indigo-50/90 dark:bg-indigo-950/60 border-l-4 border-l-indigo-600 font-semibold' 
                    : 'hover:bg-slate-50 dark:hover:bg-slate-800/40',
                  item.isDuplicate 
                    ? 'bg-rose-50/70 dark:bg-rose-955/30 border-l-4 border-l-rose-600' 
                    : !item.matchedInstrumentador 
                      ? 'bg-amber-50/60 dark:bg-amber-955/20 border-l-4 border-l-amber-500' 
                      : ''
                ]"
              >
                <!-- Archivo -->
                <td class="px-3 py-2.5 font-bold text-slate-900 dark:text-slate-100">
                  <div class="flex items-center justify-between gap-1.5">
                    <div class="flex items-center gap-1.5 truncate">
                      <span class="text-base shrink-0">📄</span>
                      <span class="truncate block max-w-[140px]" :title="item.name">{{ item.name }}</span>
                    </div>
                    <div class="flex items-center gap-1">
                      <button 
                        @click.stop="openComprobanteModal(item)"
                        class="px-2 py-0.5 rounded text-[10px] font-extrabold bg-indigo-50 hover:bg-indigo-100 text-indigo-700 dark:bg-indigo-950/80 dark:hover:bg-indigo-900 dark:text-indigo-300 border border-indigo-200 dark:border-indigo-800 transition cursor-pointer shrink-0 flex items-center gap-1 active:scale-95"
                        title="Ver comprobante con zoom"
                      >
                        <span>👁️ Ver</span>
                      </button>
                      <button 
                        @click.stop="removeFileItem(item)"
                        class="p-1 rounded text-rose-500 hover:text-white hover:bg-rose-600 dark:text-rose-400 dark:hover:bg-rose-600 dark:hover:text-white border border-rose-200 dark:border-rose-900/60 transition cursor-pointer shrink-0 flex items-center justify-center active:scale-95"
                        title="Quitar comprobante del lote"
                      >
                        <Trash2 class="w-3.5 h-3.5" />
                      </button>
                    </div>
                  </div>

                  <!-- BADGES DE ESTADO Y DUPLICIDAD -->
                  <div class="flex items-center gap-1 mt-1 flex-wrap">
                    <span v-if="item.isCached" class="text-[9px] px-1.5 py-0.2 rounded bg-slate-200 dark:bg-slate-800 text-slate-700 dark:text-slate-300 font-mono font-bold">CACHE SHA-256</span>
                    <span v-if="item.isAiCombined" class="text-[9px] px-1.5 py-0.2 rounded bg-teal-100 dark:bg-teal-950 text-teal-900 dark:text-teal-200 font-bold border border-teal-200 dark:border-teal-800" :title="`Combinación exacta calculada de ${item.aiCombinedCount} cirugías`">
                      🧮 {{ item.aiCombinedCount }} CX combinadas
                    </span>
                    <span v-if="item.matchType === 'regla_aprendida'" class="text-[9px] px-1.5 py-0.2 rounded bg-indigo-100 dark:bg-indigo-950 text-indigo-900 dark:text-indigo-200 font-bold border border-indigo-200 dark:border-indigo-800" :title="`Cuenta vinculada por regla aprendida: ${item.titularAprendido || ''}`">
                      🏷️ Titular aprendido
                    </span>
                    <span v-if="item.observaciones" class="text-[9px] px-1.5 py-0.2 rounded bg-amber-100 dark:bg-amber-950 text-amber-900 dark:text-amber-200 font-bold" title="Tiene observaciones">📝 Nota</span>
                  </div>

                  <!-- ALERTA DE DUPLICIDAD VISUAL -->
                  <div v-if="item.isDuplicate" class="mt-1.5 p-1 bg-rose-100 dark:bg-rose-955/80 border border-rose-300 dark:border-rose-800 text-rose-900 dark:text-rose-100 rounded-md text-[9px] font-black flex items-center gap-1">
                    <span>⚠️</span>
                    <span class="truncate">
                      {{ item.duplicateOrderInfo?.tipo === 'mismo_lote' ? 'Duplicado en lote' : `Ya utilizado en OP #${item.duplicateOrderInfo?.id} (${formatDate(item.duplicateOrderInfo?.fecha)})` }}
                    </span>
                  </div>
                </td>

                <!-- Destinatario -->
                <td class="px-3 py-2.5">
                  <div v-if="item.extractedData" class="space-y-0.5">
                    <span class="font-extrabold text-slate-900 dark:text-white block truncate max-w-[190px]" :title="item.extractedData.destinatario_nombre">
                      {{ item.extractedData.destinatario_nombre || 'Sin nombre' }}
                    </span>
                    <span v-if="item.extractedData.destinatario_cuit_cuil" class="text-[11px] text-slate-600 dark:text-slate-300 font-mono font-bold block">
                      CUIT: {{ item.extractedData.destinatario_cuit_cuil }}
                    </span>
                    <span v-if="item.extractedData.concepto" class="text-[10px] text-slate-500 dark:text-slate-400 italic block truncate max-w-[190px]" :title="item.extractedData.concepto">
                      Ref: {{ item.extractedData.concepto }}
                    </span>
                  </div>
                  <div v-else-if="item.status === 'processing'" class="flex items-center gap-2 py-0.5">
                    <div class="relative flex items-center justify-center shrink-0">
                      <span class="animate-ping absolute inline-flex h-3.5 w-3.5 rounded-full bg-indigo-400 opacity-75"></span>
                      <span class="relative inline-flex rounded-full h-2.5 w-2.5 bg-indigo-600"></span>
                    </div>
                    <div class="flex flex-col">
                      <span class="text-xs font-black bg-gradient-to-r from-indigo-600 via-purple-600 to-indigo-600 bg-clip-text text-transparent animate-pulse">
                        Leyendo datos...
                      </span>
                      <span class="text-[9px] text-slate-400 font-mono font-semibold">Procesamiento IA + SHA-256</span>
                    </div>
                  </div>
                  <span v-else class="text-slate-500 dark:text-slate-400 italic">Sin datos</span>
                </td>

                <!-- Monto -->
                <td class="px-3 py-2.5 text-right font-mono font-black text-xs text-indigo-700 dark:text-indigo-300">
                  <div v-if="editingMontoFileId === item.id" class="flex items-center justify-end gap-1">
                    <span class="text-xs text-slate-500 font-bold">$</span>
                    <input 
                      type="number" 
                      v-model.number="tempEditingMonto" 
                      @keydown.enter="saveInlineMonto(item)" 
                      @keydown.esc="cancelInlineMonto" 
                      class="w-24 px-1.5 py-0.5 text-right font-mono text-xs rounded border border-indigo-500 bg-white dark:bg-slate-800 text-slate-900 dark:text-white"
                      autofocus
                    />
                    <button @click="saveInlineMonto(item)" class="px-1 text-emerald-600 hover:text-emerald-700 font-bold text-xs" title="Guardar">✓</button>
                    <button @click="cancelInlineMonto" class="px-1 text-slate-400 hover:text-slate-600 font-bold text-xs" title="Cancelar">✕</button>
                  </div>
                  <div v-else class="flex items-center justify-end gap-1 group">
                    <span 
                      @dblclick="startInlineMonto(item)"
                      :class="[
                        'cursor-pointer hover:underline transition-colors',
                        (!item.extractedData?.monto_transferido || item.extractedData?.monto_transferido === 0) ? 'text-amber-600 dark:text-amber-400 font-bold' : ''
                      ]"
                      title="Doble clic para editar importe"
                    >
                      ${{ formatNumber(item.extractedData?.monto_transferido || 0) }}
                    </span>
                    <button 
                      v-if="!item.extractedData?.monto_transferido || item.extractedData?.monto_transferido === 0" 
                      @click.stop="startInlineMonto(item)" 
                      class="px-1.5 py-0.5 rounded text-[9px] bg-amber-100 hover:bg-amber-200 text-amber-900 dark:bg-amber-950 dark:text-amber-200 font-bold cursor-pointer transition"
                      title="Ingresar monto manual"
                    >
                      + Monto
                    </button>
                  </div>
                </td>

                <!-- Instrumentador -->
                <td class="px-3 py-2.5">
                  <div v-if="item.matchedInstrumentador && item.matchedInstrumentador.dni && item.matchedInstrumentador.dni !== 'erp-match'" class="space-y-1">
                    <div class="flex items-center justify-between gap-1">
                      <span class="font-black text-slate-900 dark:text-white truncate max-w-[130px]" :title="item.matchedInstrumentador.nombre">
                        {{ item.matchedInstrumentador.nombre }}
                      </span>
                      <button 
                        @click="openInstrumentadorSearchModal(item)" 
                        class="text-[10px] text-indigo-600 dark:text-indigo-400 hover:underline font-bold shrink-0 cursor-pointer"
                      >
                        Cambiar
                      </button>
                    </div>

                    <!-- Botón único unificado para mensaje + link -->
                    <button 
                      @click="copyWhatsAppMessage(item)"
                      class="px-2 py-1 rounded-lg text-[10px] font-black bg-emerald-50 hover:bg-emerald-100 dark:bg-emerald-955 dark:hover:bg-emerald-900 text-emerald-700 dark:text-emerald-300 border border-emerald-200 dark:border-emerald-800 transition cursor-pointer flex items-center gap-1.5 shadow-2xs active:scale-95"
                      title="Copiar mensaje de aviso para WhatsApp con el link al portal"
                    >
                      <svg class="w-3.5 h-3.5" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="2">
                        <path stroke-linecap="round" stroke-linejoin="round" d="M8 12h.01M12 12h.01M16 12h.01M21 12c0 4.418-4.03 8-9 8a9.863 9.863 0 01-4.255-.949L3 20l1.395-3.72C3.512 15.042 3 13.574 3 12c0-4.418 4.03-8 9-8s9 3.582 9 8z" />
                      </svg>
                      <span>Copiar Mensaje + Link</span>
                    </button>
                  </div>

                  <div v-else class="w-full">
                    <button 
                      @click="openInstrumentadorSearchModal(item)"
                      class="w-full px-2.5 py-1 bg-amber-100 hover:bg-amber-200 dark:bg-amber-950/80 dark:hover:bg-amber-900 text-amber-900 dark:text-amber-200 font-black text-xs rounded-lg transition cursor-pointer flex items-center justify-between gap-1 border border-amber-300 dark:border-amber-700"
                    >
                      <span class="truncate">🔍 Asignar...</span>
                      <span>➔</span>
                    </button>
                  </div>
                </td>

                <!-- Acción -->
                <td class="px-3 py-2.5 text-right pr-3">
                  <button 
                    @click="openImputacionModal(item)" 
                    :disabled="!item.matchedInstrumentador || !item.matchedInstrumentador.dni || item.matchedInstrumentador.dni === 'erp-match'"
                    :class="[
                      'px-2.5 py-1.5 rounded-lg text-xs font-black transition cursor-pointer shadow-xs w-full max-w-[130px] text-center',
                      item.isConfirmed
                        ? item.saldoPendienteInterno > 0 
                          ? 'bg-indigo-600 text-white' 
                          : 'bg-emerald-600 text-white'
                        : activeFileId === item.id 
                          ? 'bg-indigo-600 text-white ring-2 ring-indigo-400' 
                          : 'bg-slate-900 hover:bg-slate-800 dark:bg-slate-100 dark:hover:bg-white text-white dark:text-slate-900 disabled:opacity-30 disabled:cursor-not-allowed'
                    ]"
                  >
                    <span v-if="item.isConfirmed">
                      {{ item.saldoPendienteInterno > 0 ? `✓ Parcial ($${formatNumber(item.saldoPendienteInterno)})` : '✓ Conciliado' }}
                    </span>
                    <span v-else>Vincular CX ➔</span>
                  </button>
                </td>
              </tr>
            </tbody>
          </table>
        </div>

        <!-- VISTA MÓVIL (< 640px) -->
        <div class="block sm:hidden divide-y divide-slate-200 dark:divide-slate-800">
          <div 
            v-for="item in filteredBatchFiles" 
            :key="item.id"
            :class="[
              'p-3 space-y-2 text-xs',
              activeFileId === item.id ? 'bg-indigo-50/80 dark:bg-indigo-955/40 border-l-4 border-l-indigo-600' : '',
              item.isDuplicate ? 'bg-rose-50/80 dark:bg-rose-955/30 border-l-4 border-l-rose-600' : !item.matchedInstrumentador ? 'bg-amber-50/60 dark:bg-amber-955/20 border-l-4 border-l-amber-500' : ''
            ]"
          >
            <div class="flex items-center justify-between gap-2">
              <div class="flex items-center gap-1.5 truncate">
                <span class="font-extrabold text-slate-900 dark:text-white truncate">📄 {{ item.name }}</span>
                <div class="flex items-center gap-1 shrink-0">
                  <button 
                    @click.stop="openComprobanteModal(item)"
                    class="px-2 py-0.5 rounded text-[10px] font-extrabold bg-indigo-50 hover:bg-indigo-100 text-indigo-700 dark:bg-indigo-950/80 dark:hover:bg-indigo-900 dark:text-indigo-300 border border-indigo-200 dark:border-indigo-800 transition cursor-pointer flex items-center gap-1 active:scale-95"
                    title="Ver comprobante"
                  >
                    <span>👁️ Ver</span>
                  </button>
                  <button 
                    @click.stop="removeFileItem(item)"
                    class="p-1 rounded text-rose-500 hover:text-white hover:bg-rose-600 dark:text-rose-400 dark:hover:bg-rose-600 dark:hover:text-white border border-rose-200 dark:border-rose-900/60 transition cursor-pointer flex items-center justify-center active:scale-95"
                    title="Quitar comprobante"
                  >
                    <Trash2 class="w-3 h-3" />
                  </button>
                </div>
              </div>
              <span class="font-mono font-black text-xs text-indigo-700 dark:text-indigo-300 shrink-0">
                ${{ formatNumber(item.extractedData?.monto_transferido || 0) }}
              </span>
            </div>

            <!-- BADGES EN MÓVIL -->
            <div class="flex items-center gap-1 flex-wrap">
              <span v-if="item.isCached" class="text-[9px] px-1.5 py-0.2 rounded bg-slate-200 dark:bg-slate-800 text-slate-700 dark:text-slate-300 font-mono font-bold">CACHE SHA-256</span>
              <span v-if="item.isAiCombined" class="text-[9px] px-1.5 py-0.2 rounded bg-teal-100 dark:bg-teal-950 text-teal-900 dark:text-teal-200 font-bold border border-teal-200 dark:border-teal-800">
                🧮 {{ item.aiCombinedCount }} CX combinadas
              </span>
              <span v-if="item.matchType === 'regla_aprendida'" class="text-[9px] px-1.5 py-0.2 rounded bg-indigo-100 dark:bg-indigo-950 text-indigo-900 dark:text-indigo-200 font-bold border border-indigo-200 dark:border-indigo-800">
                🏷️ Titular aprendido
              </span>
            </div>

            <!-- ALERTA DUPLICIDAD EN MÓVIL -->
            <div v-if="item.isDuplicate" class="p-1.5 bg-rose-100 dark:bg-rose-955 border border-rose-300 dark:border-rose-800 text-rose-900 dark:text-rose-100 rounded-lg text-[10px] font-black flex items-center gap-1.5">
              <span>⚠️</span>
              <span>{{ item.duplicateOrderInfo?.tipo === 'mismo_lote' ? 'Duplicado en este lote' : `Ya utilizado en OP #${item.duplicateOrderInfo?.id} (${formatDate(item.duplicateOrderInfo?.fecha)})` }}</span>
            </div>

            <div class="text-xs text-slate-700 dark:text-slate-300">
              <span class="font-black text-slate-900 dark:text-white block">
                Destinatario: {{ item.extractedData?.destinatario_nombre || 'Sin datos' }}
              </span>
              <span v-if="item.extractedData?.destinatario_cuit_cuil" class="text-[11px] font-mono text-slate-600 dark:text-slate-400 font-bold block">
                CUIT: {{ item.extractedData.destinatario_cuit_cuil }}
              </span>
              <span v-if="item.extractedData?.concepto" class="text-[10px] text-slate-500 italic block">
                Ref: {{ item.extractedData.concepto }}
              </span>
            </div>

            <div class="pt-1 flex flex-col gap-1.5">
              <div v-if="item.matchedInstrumentador && item.matchedInstrumentador.dni && item.matchedInstrumentador.dni !== 'erp-match'" class="space-y-1 bg-emerald-50 dark:bg-emerald-955/60 p-2 rounded-lg border border-emerald-200 dark:border-emerald-800">
                <div class="flex items-center justify-between text-xs">
                  <span class="font-black text-emerald-900 dark:text-emerald-200">
                    ✓ {{ item.matchedInstrumentador.nombre }}
                  </span>
                  <button @click="openInstrumentadorSearchModal(item)" class="text-[11px] text-indigo-600 font-extrabold underline">Cambiar</button>
                </div>
                <div class="pt-0.5">
                  <button 
                    @click="copyWhatsAppMessage(item)"
                    class="w-full py-1 rounded-lg text-[10px] font-black bg-emerald-600 hover:bg-emerald-700 text-white transition cursor-pointer flex items-center justify-center gap-1.5 shadow-2xs active:scale-95"
                  >
                    <svg class="w-3.5 h-3.5" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="2">
                      <path stroke-linecap="round" stroke-linejoin="round" d="M8 12h.01M12 12h.01M16 12h.01M21 12c0 4.418-4.03 8-9 8a9.863 9.863 0 01-4.255-.949L3 20l1.395-3.72C3.512 15.042 3 13.574 3 12c0-4.418 4.03-8 9-8s9 3.582 9 8z" />
                    </svg>
                    <span>Copiar Mensaje + Link</span>
                  </button>
                </div>
              </div>

              <div v-else>
                <button 
                  @click="openInstrumentadorSearchModal(item)"
                  class="w-full py-1.5 bg-amber-100 hover:bg-amber-200 text-amber-900 font-black text-xs rounded-xl flex items-center justify-center gap-1 border border-amber-300"
                >
                  <span>🔍 Asignar instrumentador...</span>
                </button>
              </div>

              <button 
                @click="openImputacionModal(item)" 
                :disabled="!item.matchedInstrumentador || !item.matchedInstrumentador.dni || item.matchedInstrumentador.dni === 'erp-match'"
                :class="[
                  'w-full py-2 rounded-xl text-xs font-black transition cursor-pointer text-center',
                  item.isConfirmed
                    ? item.saldoPendienteInterno > 0 ? 'bg-indigo-600 text-white' : 'bg-emerald-600 text-white'
                    : 'bg-indigo-600 hover:bg-indigo-700 text-white disabled:opacity-30'
                ]"
              >
                <span v-if="item.isConfirmed">
                  {{ item.saldoPendienteInterno > 0 ? `✓ Parcial ($${formatNumber(item.saldoPendienteInterno)})` : '✓ Conciliado' }}
                </span>
                <span v-else>Vincular Cirugías ➔</span>
              </button>
            </div>
          </div>
        </div>
      </section>

    </div>

    <!-- PESTAÑA 2: HISTORIAL DE CONCILIACIONES EFECTUADAS CORRECTAMENTE -->
    <div v-else-if="activeMainTab === 'historial'" class="space-y-4">
      
      <!-- Buscador y Métricas de Historial -->
      <section class="bg-white dark:bg-slate-900 p-4 rounded-2xl border border-slate-200 dark:border-slate-800 shadow-2xs flex flex-col md:flex-row md:items-center justify-between gap-3 text-xs">
        <div class="relative flex-1">
          <input 
            type="text" 
            v-model="historialSearchQuery" 
            placeholder="🔍 Buscar por profesional, DNI u observaciones en el historial..." 
            class="w-full bg-slate-50 dark:bg-slate-950 border border-slate-300 dark:border-slate-700 rounded-xl px-3.5 py-2 text-xs font-bold focus:outline-none focus:ring-2 focus:ring-indigo-500"
          />
        </div>

        <!-- Selector de Filtro (Conciliaciones vs Todas) -->
        <div class="flex items-center gap-1 bg-slate-100 dark:bg-slate-800 p-1 rounded-xl shrink-0">
          <button 
            @click="historialFilterType = 'conciliaciones'"
            :class="[
              'px-3 py-1.5 rounded-lg text-xs font-black transition cursor-pointer',
              historialFilterType === 'conciliaciones' 
                ? 'bg-white dark:bg-slate-900 text-indigo-600 dark:text-indigo-400 shadow-2xs' 
                : 'text-slate-600 dark:text-slate-400 hover:text-slate-900'
            ]"
          >
            ⚡ Solo Conciliaciones
          </button>
          <button 
            @click="historialFilterType = 'todas'"
            :class="[
              'px-3 py-1.5 rounded-lg text-xs font-black transition cursor-pointer',
              historialFilterType === 'todas' 
                ? 'bg-white dark:bg-slate-900 text-indigo-600 dark:text-indigo-400 shadow-2xs' 
                : 'text-slate-600 dark:text-slate-400 hover:text-slate-900'
            ]"
          >
            📜 Todas las Órdenes
          </button>
        </div>

        <button @click="fetchConciliacionesHistorial" class="px-3.5 py-2 bg-slate-100 hover:bg-slate-200 dark:bg-slate-800 text-slate-800 dark:text-slate-200 font-extrabold rounded-xl transition cursor-pointer flex items-center justify-center gap-1 shrink-0">
          <span>🔄 Actualizar Historial</span>
        </button>
      </section>

      <!-- TABLA DE HISTORIAL -->
      <section class="bg-white dark:bg-slate-900 rounded-2xl border border-slate-200 dark:border-slate-800 shadow-sm overflow-hidden">
        <div v-if="isHistorialLoading" class="p-8 text-center text-xs font-bold text-indigo-600 dark:text-indigo-400 animate-pulse">
          🌀 Cargando historial de conciliaciones desde Supabase...
        </div>

        <div v-else-if="groupedHistorialConciliaciones.length > 0" class="w-full overflow-x-auto">
          <table class="w-full text-left border-collapse text-xs">
            <thead>
              <tr class="bg-slate-100 dark:bg-slate-800/80 text-slate-800 dark:text-slate-200 font-extrabold uppercase tracking-wider text-[10px] border-b-2 border-slate-300 dark:border-slate-700">
                <th class="px-4 py-3.5 min-w-[280px]">Lote / Período Libro Mayor</th>
                <th class="px-4 py-3.5 text-right min-w-[140px]">Libro Mayor (ERP)</th>
                <th class="px-4 py-3.5 text-right min-w-[140px]">Abonado (Gestión IQ)</th>
                <th class="px-4 py-3.5 min-w-[220px]">Diferencia / Motivo</th>
                <th class="px-4 py-3.5 text-right min-w-[160px] pr-5">Acciones</th>
              </tr>
            </thead>
            <tbody class="divide-y divide-slate-200 dark:divide-slate-800">
              <template v-for="group in groupedHistorialConciliaciones" :key="group.key">
                
                <!-- FILA PADRE: LOTE DE CONCILIACIÓN CON COMPARATIVA LIBRO MAYOR VS ABONADO -->
                <tr 
                  :class="[
                    'transition-colors select-none',
                    group.isConciliacion 
                      ? 'bg-indigo-50/70 hover:bg-indigo-100/90 dark:bg-indigo-950/40 dark:hover:bg-indigo-900/60 border-l-4 border-l-indigo-600' 
                      : 'bg-slate-50 hover:bg-slate-100 dark:bg-slate-900 dark:hover:bg-slate-800/60'
                  ]"
                >
                  <!-- Columna 1: Nombre de Conciliación + Fecha Libro Mayor -->
                  <td class="px-4 py-3.5 font-mono cursor-pointer" @click="toggleHistorialGroup(group.key)">
                    <div class="flex items-center gap-2 flex-wrap">
                      <svg 
                        :class="['w-4 h-4 text-indigo-600 dark:text-indigo-400 transition-transform duration-200 shrink-0', expandedGroupKeys[group.key] ? 'rotate-90' : '']" 
                        fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="2.5"
                      >
                        <path stroke-linecap="round" stroke-linejoin="round" d="M9 5l7 7-7 7" />
                      </svg>
                      
                      <span class="font-black text-slate-950 dark:text-white text-xs sm:text-sm">
                        {{ group.headerDisplayTitle }}
                      </span>

                      <span v-if="group.isConciliacion" class="px-2 py-0.5 rounded-full text-[10px] font-black bg-indigo-200 text-indigo-900 dark:bg-indigo-900 dark:text-indigo-200 border border-indigo-300 dark:border-indigo-800 shadow-2xs">
                        ⚡ {{ group.ordenes.length }} {{ group.ordenes.length === 1 ? 'pago' : 'pagos' }}
                      </span>
                    </div>

                    <div class="flex items-center gap-3 text-[10px] text-slate-500 font-semibold mt-1 ml-6 flex-wrap">
                      <span>Emitido GIQ: <strong class="text-slate-700 dark:text-slate-300">{{ formatDate(group.fecha) }}</strong></span>
                      <span v-if="group.periodoLibroMayor">·</span>
                      <span v-if="group.periodoLibroMayor" class="text-indigo-600 dark:text-indigo-400 font-bold">
                        📁 Período ERP: {{ group.periodoLibroMayor }}
                      </span>
                    </div>
                  </td>

                  <!-- Columna 2: Total Libro Mayor ERP -->
                  <td class="px-4 py-3.5 text-right font-mono font-bold text-slate-700 dark:text-slate-300 text-xs">
                    <div>
                      ${{ formatNumber(group.montoErp) }}
                    </div>
                    <span class="text-[9px] text-slate-400 uppercase tracking-tight block">Total Planilla ERP</span>
                  </td>

                  <!-- Columna 3: Total Abonado en Gestión IQ -->
                  <td class="px-4 py-3.5 text-right font-mono font-black text-indigo-700 dark:text-indigo-300 text-sm">
                    <div>
                      ${{ formatNumber(group.totalMonto) }}
                    </div>
                    <span class="text-[9px] text-indigo-500/80 uppercase tracking-tight block">{{ group.ordenes.length }} orden{{ group.ordenes.length > 1 ? 'es' : '' }}</span>
                  </td>

                  <!-- Columna 4: Diferencia y Motivo explicativo -->
                  <td class="px-4 py-3.5 text-xs max-w-xs">
                    <div class="flex items-center gap-1.5 mb-1">
                      <span 
                        v-if="Math.abs(group.diferenciaMonto) < 0.01"
                        class="px-2 py-0.5 rounded-full text-[10px] font-black bg-emerald-100 text-emerald-800 dark:bg-emerald-950 dark:text-emerald-300 border border-emerald-300 dark:border-emerald-800"
                      >
                        ✓ $0 Exacto (Cuadrado)
                      </span>
                      <span 
                        v-else-if="group.diferenciaMonto < 0"
                        class="px-2 py-0.5 rounded-full text-[10px] font-black bg-amber-100 text-amber-800 dark:bg-amber-950 dark:text-amber-300 border border-amber-300 dark:border-amber-800"
                      >
                        -$ {{ formatNumber(Math.abs(group.diferenciaMonto)) }}
                      </span>
                      <span 
                        v-else
                        class="px-2 py-0.5 rounded-full text-[10px] font-black bg-indigo-100 text-indigo-800 dark:bg-indigo-950 dark:text-indigo-300 border border-indigo-300 dark:border-indigo-800"
                      >
                        +$ {{ formatNumber(group.diferenciaMonto) }}
                      </span>
                    </div>

                    <span class="text-[11px] font-medium text-slate-600 dark:text-slate-400 block truncate" :title="group.motivoDiferencia">
                      {{ group.motivoDiferencia }}
                    </span>
                  </td>

                  <!-- Columna 5: Acciones (Ver Detalles + Desplegar Órdenes) -->
                  <td class="px-4 py-3.5 text-right pr-5">
                    <div class="flex items-center justify-end gap-1.5 flex-nowrap">
                      <button 
                        @click.stop="openDetalleLoteModal(group)"
                        type="button"
                        class="px-2.5 py-1.5 bg-indigo-50 hover:bg-indigo-100 dark:bg-indigo-950/60 dark:hover:bg-indigo-900/80 text-indigo-700 dark:text-indigo-300 border border-indigo-200 dark:border-indigo-800 font-extrabold text-[11px] rounded-xl transition cursor-pointer shadow-2xs flex items-center gap-1 shrink-0 active:scale-95"
                        title="Ver comparativa completa del Libro Mayor vs Abonado"
                      >
                        <span>🔍 Ver Detalles</span>
                      </button>

                      <button 
                        @click="toggleHistorialGroup(group.key)"
                        type="button"
                        class="px-2.5 py-1.5 bg-white dark:bg-slate-800 hover:bg-slate-100 dark:hover:bg-slate-700 text-slate-700 dark:text-slate-300 border border-slate-200 dark:border-slate-700 font-extrabold text-[11px] rounded-xl shadow-2xs transition cursor-pointer shrink-0"
                      >
                        {{ expandedGroupKeys[group.key] ? '▲ Ocultar' : '▼ Órdenes' }}
                      </button>
                    </div>
                  </td>
                </tr>

                <!-- FILAS HIJAS: ÓRDENES INDIVIDUALES (DESPLEGADAS AL HACER CLIC) -->
                <template v-if="expandedGroupKeys[group.key]">
                  <tr 
                    v-for="orden in group.ordenes" 
                    :key="`orden-${orden.id}`" 
                    class="bg-slate-50/70 dark:bg-slate-950/80 hover:bg-indigo-50/40 dark:hover:bg-indigo-950/20 transition-colors border-l-4 border-l-indigo-400 dark:border-l-indigo-600 text-xs"
                  >
                    <!-- Col 1: OP-ID y Profesional -->
                    <td class="px-4 py-2.5 pl-8">
                      <div class="flex items-center gap-2 flex-wrap">
                        <span class="font-mono font-black text-indigo-700 dark:text-indigo-400 bg-indigo-50 dark:bg-indigo-950/60 px-2 py-0.5 rounded-md border border-indigo-200 dark:border-indigo-800 text-[11px] shrink-0">
                          ↳ OP-{{ String(orden.id || '') }}
                        </span>
                        <span class="font-extrabold text-slate-900 dark:text-white text-xs">
                          {{ formatInstrumentadorNames(orden.instrumentadores_nombres) }}
                        </span>
                      </div>
                      <div class="text-[10px] text-slate-500 font-medium mt-0.5 ml-4 flex items-center gap-2">
                        <span>DNI: <strong class="font-mono text-slate-700 dark:text-slate-300">{{ formatInstrumentadorDnis(orden.instrumentadores_dnis) }}</strong></span>
                        <span>·</span>
                        <span>Emitido: {{ formatDate(orden.fecha_emision) }}</span>
                      </div>
                    </td>

                    <!-- Col 2: Indicador ERP -->
                    <td class="px-4 py-2.5 text-right font-mono text-slate-400 text-xs">
                      <span class="text-[10px] text-slate-400 bg-slate-100 dark:bg-slate-800/60 px-1.5 py-0.5 rounded font-mono">ERP Match</span>
                    </td>

                    <!-- Col 3: Monto Liquidado -->
                    <td class="px-4 py-2.5 text-right font-mono font-black text-slate-900 dark:text-white text-xs">
                      ${{ formatNumber(orden.monto_total_general || orden.monto_total || orden.monto || 0) }}
                    </td>

                    <!-- Col 4: Notas / Referencia de Operación -->
                    <td class="px-4 py-2.5 text-slate-600 dark:text-slate-400 text-[11px]" :title="orden.notas">
                      {{ orden.notas || 'Sin notas adicionales' }}
                    </td>

                    <!-- Col 5: Botón PDF Detalle -->
                    <td class="px-4 py-2.5 text-right pr-5">
                      <button 
                        @click.stop="downloadIndividualOrderPdf(orden)"
                        :disabled="loadingPdfOrdenId === orden.id"
                        class="px-2.5 py-1 bg-white dark:bg-slate-800 hover:bg-indigo-50 dark:hover:bg-indigo-950/60 text-indigo-700 dark:text-indigo-300 border border-indigo-200 dark:border-indigo-800 font-extrabold text-[11px] rounded-lg transition cursor-pointer inline-flex items-center gap-1.5 active:scale-95 disabled:opacity-50 shadow-2xs"
                        title="Descargar comprobante PDF oficial de esta orden"
                      >
                        <div v-if="loadingPdfOrdenId === orden.id" class="w-3 h-3 border-2 border-indigo-500 border-t-transparent rounded-full animate-spin"></div>
                        <span v-else>📄 PDF Detalle</span>
                      </button>
                    </td>
                  </tr>
                </template>

              </template>
            </tbody>
          </table>
        </div>

        <div v-else class="p-8 text-center text-xs text-slate-500 font-semibold italic">
          No se encontraron conciliaciones efectuadas en el historial.
        </div>
      </section>

    </div>

    <!-- PESTAÑA 3: LIQUIDACIONES OSSUM COR (SOLO LECTURA S2S Y CRUCE CON COMPROBANTES) -->
    <div v-else-if="activeMainTab === 'ossum'" class="space-y-4">
      <section class="bg-white dark:bg-slate-900 rounded-3xl border border-slate-200/80 dark:border-slate-800 p-4 sm:p-5 space-y-4 shadow-sm">
        <div class="flex flex-col sm:flex-row sm:items-center justify-between gap-3">
          <div>
            <h2 class="text-sm sm:text-base font-black text-slate-900 dark:text-white">
              Liquidaciones en OSSUM COR (LIQ- / LG-)
            </h2>
            <p class="text-xs text-slate-500 dark:text-slate-400">
              Consultá liquidaciones y cruzalas por CUIT, CBU, alias o monto contra los comprobantes cargados en el conciliador.
            </p>
          </div>
          <button
            type="button"
            @click="fetchOssumLiquidaciones"
            :disabled="ossumLoading"
            class="px-4 py-2 rounded-xl bg-indigo-600 hover:bg-indigo-700 text-white text-xs font-extrabold cursor-pointer disabled:opacity-50 shrink-0"
          >
            {{ ossumLoading ? 'Consultando...' : 'Buscar en OSSUM COR' }}
          </button>
        </div>

        <div class="grid grid-cols-2 sm:grid-cols-5 gap-2.5">
          <input
            v-model="ossumFilters.numero"
            @keyup.enter="fetchOssumLiquidaciones"
            type="text"
            placeholder="N° Liquidación (ej. LIQ-000025)"
            class="px-3 py-2 rounded-xl border border-slate-200 dark:border-slate-700 bg-slate-50 dark:bg-slate-800 text-xs font-medium"
          />
          <input
            v-model="ossumFilters.lote"
            @keyup.enter="fetchOssumLiquidaciones"
            type="text"
            placeholder="N° Lote (ej. LG-000003)"
            class="px-3 py-2 rounded-xl border border-slate-200 dark:border-slate-700 bg-slate-50 dark:bg-slate-800 text-xs font-medium"
          />
          <select
            v-model="ossumFilters.state"
            class="px-3 py-2 rounded-xl border border-slate-200 dark:border-slate-700 bg-slate-50 dark:bg-slate-800 text-xs font-bold"
          >
            <option value="Confirmada">Estado: Confirmada</option>
            <option value="all">Estado: Todas</option>
            <option value="Anulada">Estado: Anulada</option>
          </select>
          <input
            v-model="ossumFilters.from"
            type="date"
            class="px-3 py-2 rounded-xl border border-slate-200 dark:border-slate-700 bg-slate-50 dark:bg-slate-800 text-xs font-medium"
          />
          <input
            v-model="ossumFilters.to"
            type="date"
            class="px-3 py-2 rounded-xl border border-slate-200 dark:border-slate-700 bg-slate-50 dark:bg-slate-800 text-xs font-medium"
          />
        </div>

        <div v-if="ossumWarning" class="p-3 rounded-xl bg-amber-50 dark:bg-amber-950/40 border border-amber-200 dark:border-amber-800 text-xs font-semibold text-amber-900 dark:text-amber-200">
          ⚠️ {{ ossumWarning }}
        </div>

        <div v-if="ossumLiquidaciones.length > 0" class="space-y-3">
          <div
            v-for="liq in ossumLiquidaciones"
            :key="liq.numero"
            :class="[
              'rounded-2xl border p-4 space-y-3 transition-all',
              String(liq.state || '').toLowerCase() === 'anulada'
                ? 'bg-rose-50/40 dark:bg-rose-950/20 border-rose-200 dark:border-rose-900 opacity-75'
                : 'bg-slate-50/60 dark:bg-slate-950/40 border-slate-200 dark:border-slate-800'
            ]"
          >
            <div class="flex flex-wrap items-start justify-between gap-3">
              <div class="space-y-1">
                <div class="flex flex-wrap items-center gap-2">
                  <span class="font-mono font-black text-sm text-indigo-700 dark:text-indigo-300">{{ liq.numero }}</span>
                  <span v-if="liq.loteNumero" class="px-2 py-0.5 rounded-md bg-slate-200/80 dark:bg-slate-800 text-[11px] font-mono font-bold">
                    {{ liq.loteNumero }}
                  </span>
                  <span
                    :class="[
                      'px-2 py-0.5 rounded-full text-[10px] font-black uppercase',
                      String(liq.state || '').toLowerCase() === 'anulada'
                        ? 'bg-rose-100 text-rose-700 dark:bg-rose-900/50 dark:text-rose-300'
                        : 'bg-emerald-100 text-emerald-700 dark:bg-emerald-900/50 dark:text-emerald-300'
                    ]"
                  >
                    {{ liq.state }}
                  </span>
                  <span v-if="liq.paymentState" class="px-2 py-0.5 rounded-full text-[10px] font-bold bg-sky-100 text-sky-800 dark:bg-sky-900/50 dark:text-sky-200">
                    {{ liq.paymentState }}
                  </span>
                  <span
                    v-if="findReceiptMatchForOssumLiq(liq)"
                    class="px-2 py-0.5 rounded-full text-[10px] font-black bg-emerald-600 text-white"
                  >
                    ✓ Comprobante detectado ({{ findReceiptMatchForOssumLiq(liq).name || 'Comprobante' }})
                  </span>
                </div>
                <p class="text-xs font-extrabold text-slate-900 dark:text-white">{{ liq.professionalName || 'Profesional' }}</p>
                <p class="text-[11px] text-slate-500 dark:text-slate-400 font-mono">
                  CUIT: {{ liq.cuit || '—' }} · CBU: {{ liq.cbu || '—' }} · Alias: {{ liq.alias || '—' }}
                </p>
              </div>

              <div class="text-right space-y-1">
                <p class="text-sm font-black text-slate-900 dark:text-white font-mono">
                  Total: ${{ formatNumber(liq.totalAmount) }}
                </p>
                <p class="text-[11px] font-mono text-slate-500">
                  Pendiente: <strong class="text-amber-600 dark:text-amber-400">${{ formatNumber(liq.pendingAmount) }}</strong>
                  <span v-if="liq.extrasAmount"> · Extras: ${{ formatNumber(liq.extrasAmount) }}</span>
                </p>
                <button
                  v-if="liq.loteNumero && String(liq.state || '').toLowerCase() !== 'anulada' && Number(liq.pendingAmount ?? liq.totalAmount ?? 0) > 0"
                  type="button"
                  @click="conciliarLoteDesdeTab(liq.loteNumero)"
                  class="mt-1 px-2.5 py-1 rounded-lg bg-indigo-600 hover:bg-indigo-700 text-white text-[11px] font-bold cursor-pointer transition-colors"
                >
                  Conciliar lote {{ liq.loteNumero }} →
                </button>
              </div>
            </div>

            <div v-if="Array.isArray(liq.fees) && liq.fees.length > 0" class="border-t border-slate-200/80 dark:border-slate-800 pt-2.5">
              <p class="text-[10px] font-black uppercase tracking-wider text-slate-400 mb-1.5">
                Cirugías incluidas ({{ liq.fees.length }})
              </p>
              <div class="grid grid-cols-1 sm:grid-cols-2 gap-1.5">
                <div
                  v-for="(fee, fIdx) in liq.fees"
                  :key="fee.surgeryId || fIdx"
                  class="flex items-center justify-between gap-2 px-2.5 py-1.5 rounded-lg bg-white dark:bg-slate-900 border border-slate-200/70 dark:border-slate-800 text-[11px]"
                >
                  <div class="truncate">
                    <span class="font-mono font-bold text-indigo-600 dark:text-indigo-400">
                      {{ fee.giqIdCirugia || fee.surgeryVisibleNumber || 'OSSUM' }}
                    </span>
                    <span class="font-bold text-slate-800 dark:text-slate-200 ml-1.5">{{ fee.patientName || 'Sin paciente' }}</span>
                    <span v-if="!fee.giqReporteId" class="ml-1.5 px-1.5 py-0.2 rounded bg-slate-100 dark:bg-slate-800 text-[9px] font-bold text-slate-500">
                      Solo OSSUM
                    </span>
                  </div>
                  <span class="font-mono font-bold text-slate-700 dark:text-slate-300 shrink-0">
                    ${{ formatNumber(fee.totalAmount) }}
                  </span>
                </div>
              </div>
            </div>
          </div>
        </div>

        <div v-else-if="!ossumLoading" class="p-8 text-center text-xs text-slate-500 font-medium">
          No se encontraron liquidaciones para estos filtros.
        </div>
      </section>
    </div>

    <!-- MODAL: SELECCIONAR LIQUIDACIÓN GENERAL OSSUM COR (LG-) -->
    <div v-if="showOssumLoteModal" class="fixed inset-0 z-50 bg-slate-950/75 backdrop-blur-sm flex items-center justify-center p-3 sm:p-5" @click.self="showOssumLoteModal = false">
      <div class="bg-white dark:bg-slate-900 rounded-3xl border border-slate-200 dark:border-slate-800 max-w-2xl w-full p-5 sm:p-6 shadow-2xl space-y-4 max-h-[88vh] flex flex-col">
        <div class="flex items-center justify-between gap-3">
          <div>
            <h3 class="text-base sm:text-lg font-black text-slate-900 dark:text-white">
              Seleccionar Liquidación General (OSSUM COR)
            </h3>
            <p class="text-xs text-slate-500 dark:text-slate-400">
              Liquidaciones pendientes de Médicos e Instrumentadores por lote.
            </p>
          </div>
          <button @click="showOssumLoteModal = false" class="px-2.5 py-1 rounded-lg bg-slate-100 dark:bg-slate-800 text-xs font-bold cursor-pointer">✕</button>
        </div>

        <div class="flex gap-2">
          <input
            v-model="manualOssumLoteInput"
            @keyup.enter="importarLoteOssum(manualOssumLoteInput)"
            type="text"
            placeholder="Buscar o ingresar N° Lote (ej. LG-000003)"
            class="flex-1 px-3.5 py-2 rounded-xl border border-slate-200 dark:border-slate-700 bg-slate-50 dark:bg-slate-800 text-xs font-bold"
          />
          <button
            type="button"
            @click="importarLoteOssum(manualOssumLoteInput)"
            :disabled="!manualOssumLoteInput.trim() || ossumLotesLoading"
            class="px-4 py-2 rounded-xl bg-indigo-600 hover:bg-indigo-700 text-white text-xs font-extrabold cursor-pointer disabled:opacity-50"
          >
            Cargar Lote
          </button>
        </div>

        <div v-if="ossumLotesLoading" class="py-8 text-center text-xs font-bold text-slate-500">
          Consultando Liquidaciones Generales en OSSUM COR...
        </div>

        <div v-else-if="ossumLotesResumen.length > 0" class="overflow-y-auto space-y-2 pr-1">
          <button
            v-for="lote in ossumLotesResumen"
            :key="lote.loteNumero"
            type="button"
            @click="importarLoteOssum(lote.loteNumero)"
            class="w-full text-left p-3.5 rounded-2xl border border-slate-200 dark:border-slate-800 hover:border-indigo-500 bg-slate-50/70 dark:bg-slate-950/50 transition-all cursor-pointer flex items-center justify-between gap-3"
          >
            <div class="space-y-1">
              <div class="flex items-center gap-2 flex-wrap">
                <span class="font-mono font-black text-sm text-indigo-700 dark:text-indigo-300">{{ lote.loteNumero }}</span>
                <span v-if="lote.instrumentators > 0" class="px-2 py-0.5 rounded-full text-[10px] font-bold bg-blue-100 text-blue-800 dark:bg-blue-950 dark:text-blue-200">
                  {{ lote.instrumentators }} Instrumentadores
                </span>
                <span v-if="lote.doctors > 0" class="px-2 py-0.5 rounded-full text-[10px] font-bold bg-purple-100 text-purple-800 dark:bg-purple-950 dark:text-purple-200">
                  {{ lote.doctors }} Médicos
                </span>
              </div>
              <p class="text-[11px] text-slate-500">
                {{ lote.count }} liquidaciones sin saldar
              </p>
            </div>
            <div class="text-right">
              <p class="font-mono font-black text-sm text-slate-900 dark:text-white">${{ formatNumber(lote.totalPending) }}</p>
              <span class="text-[10px] font-bold text-indigo-600 dark:text-indigo-400">Importar →</span>
            </div>
          </button>
        </div>

        <div v-else class="py-8 text-center text-xs text-slate-500 italic">
          No se encontraron liquidaciones sin saldar en OSSUM COR. Podés ingresar el N° de lote manualmente arriba.
        </div>
      </div>
    </div>

    <!-- MODAL SLIM COMPACTO: VINCULACIÓN DE CIRUGÍAS -->
    <div v-if="showImputacionModal && activeFile && activeFile.matchedInstrumentador" class="fixed inset-0 z-50 bg-slate-950/70 backdrop-blur-sm flex items-center justify-center p-3 sm:p-5">
      <div class="bg-white dark:bg-slate-900 rounded-2xl border border-slate-200/90 dark:border-slate-800 max-w-4xl w-full p-4 sm:p-6 shadow-2xl space-y-4 max-h-[92vh] flex flex-col animate-in fade-in zoom-in-95 duration-200">
        
        <!-- Header Ultracompacto Slim con Iconografía Vectorial -->
        <div class="flex items-center justify-between border-b border-slate-200 dark:border-slate-800 pb-3 shrink-0">
          <div class="flex items-center gap-2.5 flex-wrap text-xs">
            <span class="inline-flex items-center gap-1 text-xs font-bold text-indigo-700 dark:text-indigo-300 bg-indigo-50 dark:bg-indigo-950/70 border border-indigo-200/80 dark:border-indigo-800/80 px-2 py-0.5 rounded-lg">
              <Sparkles class="w-3.5 h-3.5 text-indigo-600 dark:text-indigo-400" />
              <span>Vinculación</span>
            </span>
            <div class="flex items-center gap-1.5 font-bold text-slate-800 dark:text-slate-100 truncate max-w-[240px]" :title="activeFile.name">
              <FileText class="w-4 h-4 text-slate-400 shrink-0" />
              <span class="truncate">{{ activeFile.name }}</span>
            </div>
            <button 
              @click.stop="openComprobanteModal(activeFile)"
              class="px-2.5 py-1 rounded-lg text-xs font-semibold bg-slate-100 hover:bg-slate-200 text-slate-700 dark:bg-slate-800 dark:hover:bg-slate-700 dark:text-slate-200 border border-slate-300 dark:border-slate-700 transition cursor-pointer shrink-0 flex items-center gap-1.5 active:scale-95"
              title="Ver comprobante original"
            >
              <Eye class="w-3.5 h-3.5 text-indigo-600 dark:text-indigo-400" />
              <span>Ver Comprobante</span>
            </button>
            <span class="text-slate-300 dark:text-slate-700">·</span>
            <div class="flex items-center gap-1.5 font-bold text-indigo-600 dark:text-indigo-400 text-xs">
              <User class="w-3.5 h-3.5 shrink-0" />
              <span>{{ activeFile.matchedInstrumentador?.nombre }}</span>
            </div>
          </div>

          <div class="flex items-center gap-2">
            <!-- Botón Modal de Observaciones -->
            <button 
              @click="showObservacionesModal = true" 
              class="px-3 py-1.5 bg-slate-100 hover:bg-slate-200 dark:bg-slate-800 dark:hover:bg-slate-700 text-slate-700 dark:text-slate-200 font-semibold text-xs rounded-xl transition border border-slate-300 dark:border-slate-700 flex items-center gap-1.5 cursor-pointer active:scale-95"
            >
              <StickyNote class="w-3.5 h-3.5 text-slate-500 dark:text-slate-400" />
              <span>Observaciones</span>
              <span v-if="activeFile.observaciones" class="w-2 h-2 rounded-full bg-amber-500 animate-pulse"></span>
            </button>

            <button 
              @click="showImputacionModal = false" 
              class="text-slate-400 hover:text-slate-700 dark:hover:text-slate-200 hover:bg-slate-100 dark:hover:bg-slate-800 rounded-lg p-1.5 transition cursor-pointer"
              title="Cerrar (Esc)"
            >
              <X class="w-4 h-4" />
            </button>
          </div>
        </div>

        <!-- ALERTA DE DUPLICIDAD EN MODAL -->
        <div v-if="activeFile.isDuplicate" class="p-3 bg-rose-50 dark:bg-rose-955/80 border border-rose-300 dark:border-rose-800 text-rose-900 dark:text-rose-100 rounded-xl text-xs font-semibold flex flex-col sm:flex-row sm:items-center justify-between gap-2.5 shadow-xs shrink-0">
          <div class="flex items-center gap-2.5">
            <AlertTriangle class="w-5 h-5 text-rose-600 shrink-0" />
            <div class="space-y-0.5">
              <span class="font-bold text-rose-900 dark:text-rose-100 block">
                Comprobante detectado como duplicado
              </span>
              <span class="text-xs text-rose-700 dark:text-rose-300 block">
                {{ activeFile.duplicateOrderInfo?.tipo === 'mismo_lote' ? 'Este mismo número de operación ya existe en otro archivo del lote actual.' : `Este comprobante ya fue utilizado en la Orden de Pago #${activeFile.duplicateOrderInfo?.id} el ${formatDate(activeFile.duplicateOrderInfo?.fecha)}.` }}
              </span>
            </div>
          </div>
          <button 
            type="button" 
            @click="allowDuplicateProcessing(activeFile)" 
            class="px-3 py-1.5 bg-white dark:bg-slate-900 text-rose-700 dark:text-rose-300 border border-rose-300 dark:border-rose-700 rounded-lg text-xs font-bold hover:bg-rose-50 dark:hover:bg-slate-800 cursor-pointer shrink-0 active:scale-95 shadow-xs self-end sm:self-auto transition"
            title="Omitir alerta si se trata de una re-conciliación intencional"
          >
            Ignorar y Permitir
          </button>
        </div>

        <!-- Barra de Saldos Compacta con Animated UX (SlidingNumber) -->
        <div class="p-3 bg-slate-50 dark:bg-slate-800/80 rounded-xl border border-slate-200 dark:border-slate-700 shrink-0 grid grid-cols-1 sm:grid-cols-3 gap-2.5 text-center sm:text-left">
          <!-- Transferido -->
          <div class="px-3 py-1.5 bg-white dark:bg-slate-900/90 rounded-lg border border-slate-200/80 dark:border-slate-700/80 flex items-center justify-between sm:justify-start gap-2">
            <span class="text-xs font-semibold text-slate-500 dark:text-slate-400">Transferido:</span>
            <div class="text-sm font-bold text-slate-900 dark:text-white font-mono flex items-center gap-0.5">
              <span class="text-xs text-slate-400">$</span>
              <SlidingNumber :value="activeTransferMonto" :decimal-places="2" />
            </div>
          </div>

          <!-- Imputado -->
          <div class="px-3 py-1.5 bg-white dark:bg-slate-900/90 rounded-lg border border-slate-200/80 dark:border-slate-700/80 flex items-center justify-between sm:justify-start gap-2">
            <span class="text-xs font-semibold text-slate-500 dark:text-slate-400">Imputado:</span>
            <div class="text-sm font-bold text-indigo-600 dark:text-indigo-400 font-mono flex items-center gap-0.5">
              <span class="text-xs text-indigo-400">$</span>
              <SlidingNumber :value="activeAsignadoMonto" :decimal-places="2" />
            </div>
          </div>

          <!-- Saldo Pendiente -->
          <div class="px-3 py-1.5 bg-white dark:bg-slate-900/90 rounded-lg border border-slate-200/80 dark:border-slate-700/80 flex items-center justify-between sm:justify-start gap-2">
            <span class="text-xs font-semibold text-slate-500 dark:text-slate-400">Saldo Pendiente:</span>
            <div :class="['text-sm font-bold font-mono flex items-center gap-0.5', activeSaldoPendiente === 0 ? 'text-emerald-600 dark:text-emerald-400' : 'text-amber-600 dark:text-amber-400']">
              <span class="text-xs opacity-70">$</span>
              <SlidingNumber :value="activeSaldoPendiente" :decimal-places="2" />
            </div>
          </div>
        </div>

        <!-- Contenido Interior Scrollable -->
        <div class="overflow-y-auto space-y-3.5 grow pr-1 scrollbar-thin">
          
          <!-- 1. CIRUGÍAS YA VINCULADAS -->
          <div class="space-y-2">
            <div class="flex items-center justify-between text-xs font-bold text-slate-800 dark:text-slate-200">
              <div class="flex items-center gap-1.5">
                <span>Cirugías Vinculadas</span>
                <span class="px-2 py-0.5 rounded-full text-xs bg-slate-100 dark:bg-slate-800 text-slate-700 dark:text-slate-300 font-mono">
                  {{ activeCirugias.length }}
                </span>
              </div>
              <span v-if="activeAsignadoMonto > 0" class="font-mono text-indigo-600 dark:text-indigo-400 font-bold">
                Total Imputado: ${{ formatNumber(activeAsignadoMonto) }}
              </span>
            </div>

            <div v-if="activeCirugias.length > 0" class="border border-slate-200 dark:border-slate-800 rounded-xl overflow-hidden shadow-xs bg-white dark:bg-slate-900">
              <table class="w-full table-fixed text-left border-collapse text-xs">
                <thead>
                  <tr class="bg-slate-50 dark:bg-slate-800/80 text-slate-600 dark:text-slate-300 font-semibold text-xs border-b border-slate-200 dark:border-slate-700">
                    <th class="px-3 py-2 w-[15%]">Fecha</th>
                    <th class="px-3 py-2 w-[24%]">Paciente</th>
                    <th class="px-3 py-2 w-[23%]">Médico / Lugar</th>
                    <th class="px-3 py-2 w-[14%] text-right">Total CX</th>
                    <th class="px-3 py-2 w-[18%] text-right">Monto Imputado</th>
                    <th class="px-3 py-2 w-[6%] text-center">Quitar</th>
                  </tr>
                </thead>
                <tbody class="divide-y divide-slate-100 dark:divide-slate-800">
                  <tr v-for="(item, idx) in activeCirugias" :key="item.id" class="hover:bg-slate-50/80 dark:hover:bg-slate-800/50 transition-colors">
                    <td class="px-3 py-2 font-mono font-medium text-slate-600 dark:text-slate-400">
                      {{ formatDate(item.fecha_cirugia) }}
                    </td>
                    <td class="px-3 py-2 font-bold text-slate-900 dark:text-white truncate" :title="item.paciente">
                      {{ item.paciente }}
                    </td>
                    <td class="px-3 py-2 text-slate-600 dark:text-slate-400">
                      <div class="font-semibold text-slate-800 dark:text-slate-200 truncate" :title="item.medico">{{ item.medico }}</div>
                      <div class="text-[11px] text-slate-400 truncate" :title="item.lugar_cirugia">{{ item.lugar_cirugia }}</div>
                    </td>

                    <td class="px-3 py-2 text-right font-mono font-bold text-slate-800 dark:text-slate-200 whitespace-nowrap">
                      ${{ formatNumber(item.totalCx) }}
                    </td>

                    <!-- MONTO IMPUTADO EDITABLE -->
                    <td class="px-3 py-2 text-right">
                      <div class="flex items-center justify-end gap-1.5">
                        <button
                          type="button"
                          @click="item.parte1 = Math.round(activeTransferMonto / 2); saveDraftDebounced()"
                          class="px-2 py-1 text-xs font-semibold bg-indigo-50 hover:bg-indigo-100 dark:bg-indigo-950 dark:hover:bg-indigo-900 text-indigo-700 dark:text-indigo-300 rounded-md border border-indigo-200/80 dark:border-indigo-800/80 transition cursor-pointer shrink-0 flex items-center gap-0.5 active:scale-95"
                          title="Asignar el 50% de la transferencia a esta cirugía"
                        >
                          <Percent class="w-3 h-3 text-indigo-500" />
                          <span>50%</span>
                        </button>
                        <span class="text-slate-400 font-bold">$</span>
                        <input 
                          type="number" 
                          step="0.01"
                          v-model.number="item.parte1" 
                          @input="saveDraftDebounced"
                          class="w-24 px-2 py-1 bg-white dark:bg-slate-950 border border-indigo-200 dark:border-indigo-800 rounded-lg text-slate-900 dark:text-slate-100 font-mono font-bold text-xs text-right focus:outline-none focus:ring-2 focus:ring-indigo-500"
                        />
                      </div>
                    </td>

                    <td class="px-3 py-2 text-center">
                      <button 
                        type="button" 
                        @click="removeCirugiaFromActive(idx)" 
                        class="p-1 rounded-md text-slate-400 hover:text-rose-600 hover:bg-rose-50 dark:hover:bg-rose-950/50 transition cursor-pointer inline-flex items-center justify-center"
                        title="Quitar de la vinculación"
                      >
                        <Trash2 class="w-3.5 h-3.5" />
                      </button>
                    </td>
                  </tr>
                </tbody>
              </table>
            </div>

            <div v-else class="p-4 bg-slate-50 dark:bg-slate-800/40 rounded-xl border border-dashed border-slate-300 dark:border-slate-700 text-center text-xs text-slate-500 font-medium">
              Todavía no vinculaste cirugías a este comprobante. Buscá abajo en la lista o utilizá las opciones sugeridas.
            </div>
          </div>

          <!-- 2. BUSCADOR DIRECTO DE CIRUGÍAS PENDIENTES CON ENTER TECLADO -->
          <div class="pt-3 border-t border-slate-200 dark:border-slate-800 space-y-2.5">
            
            <!-- Cabecera de búsqueda y Chips de Sugerencias (50-50, 100%, ERP) -->
            <div class="space-y-2">
              <div class="flex items-center justify-between flex-wrap gap-2">
                <div class="flex items-center gap-1.5 font-bold text-xs text-slate-800 dark:text-slate-200">
                  <Search class="w-4 h-4 text-indigo-600" />
                  <span>Cirugías disponibles de {{ activeFile.matchedInstrumentador?.nombre }}</span>
                </div>

                <!-- Chips de Importes Sugeridos (50-50, 100% y Planilla ERP) -->
                <div class="flex items-center gap-1.5 flex-wrap text-xs">
                  <span class="text-xs font-semibold text-slate-500 dark:text-slate-400">Sugeridos:</span>
                  
                  <!-- Opción 50% / 50-50 -->
                  <button 
                    type="button"
                    @click="setHalfPreallocatedAmount"
                    :class="[
                      'px-2.5 py-1 rounded-lg text-xs font-semibold border transition cursor-pointer flex items-center gap-1 active:scale-95',
                      targetPreallocatedAmount === Math.round((activeSaldoPendiente > 0 ? activeSaldoPendiente : activeTransferMonto) / 2)
                        ? 'bg-indigo-600 text-white border-indigo-600 shadow-xs' 
                        : 'bg-white dark:bg-slate-800 text-slate-700 dark:text-slate-300 border-slate-200 dark:border-slate-700 hover:bg-slate-100 dark:hover:bg-slate-700'
                    ]"
                    title="Asignar el 50% del saldo en partes iguales"
                  >
                    <Percent class="w-3.5 h-3.5 text-indigo-500" />
                    <span>50% (50-50)</span>
                    <span class="font-mono opacity-90">(${{ formatNumber(Math.round((activeSaldoPendiente > 0 ? activeSaldoPendiente : activeTransferMonto) / 2)) }})</span>
                  </button>

                  <!-- Opción 100% Saldo -->
                  <button 
                    type="button"
                    @click="setFullPreallocatedAmount"
                    :class="[
                      'px-2.5 py-1 rounded-lg text-xs font-semibold border transition cursor-pointer flex items-center gap-1 active:scale-95',
                      targetPreallocatedAmount === (activeSaldoPendiente > 0 ? activeSaldoPendiente : activeTransferMonto)
                        ? 'bg-indigo-600 text-white border-indigo-600 shadow-xs' 
                        : 'bg-white dark:bg-slate-800 text-slate-700 dark:text-slate-300 border-slate-200 dark:border-slate-700 hover:bg-slate-100 dark:hover:bg-slate-700'
                    ]"
                    title="Asignar el 100% del saldo disponible"
                  >
                    <Coins class="w-3.5 h-3.5 text-amber-500" />
                    <span>100% Saldo</span>
                  </button>

                  <!-- Chips ERP adicionales si se cargó planilla -->
                  <template v-if="activeErpLiquidaciones.length > 0">
                    <span class="text-slate-300 dark:text-slate-700">|</span>
                    <button 
                      v-for="(liq, lIdx) in activeErpLiquidaciones" 
                      :key="lIdx"
                      @click="targetPreallocatedAmount = liq.monto"
                      :class="[
                        'px-2.5 py-1 rounded-lg text-xs font-semibold border transition cursor-pointer flex items-center gap-1 active:scale-95',
                        targetPreallocatedAmount === liq.monto 
                          ? 'bg-indigo-600 text-white border-indigo-600 shadow-xs' 
                          : 'bg-white dark:bg-slate-800 text-slate-700 dark:text-slate-300 border-slate-200 dark:border-slate-700 hover:bg-slate-100 dark:hover:bg-slate-700'
                      ]"
                      :title="liq.descripcion"
                    >
                      <FileSpreadsheet class="w-3.5 h-3.5 text-emerald-500" />
                      <span>ERP: ${{ formatNumber(liq.monto) }}</span>
                    </button>
                  </template>
                </div>
              </div>

              <!-- Input de Búsqueda Integrado con Atajo Enter y Checkbox de Pagadas -->
              <div class="flex flex-col sm:flex-row items-stretch sm:items-center gap-2">
                <div class="relative flex-1">
                  <Search class="w-4 h-4 text-slate-400 absolute left-3 top-1/2 -translate-y-1/2 pointer-events-none" />
                  <input 
                    type="text" 
                    v-model="surgerySearchQuery" 
                    @keydown.enter.prevent="handleSurgerySearchEnter"
                    placeholder="Buscar paciente, médico, sanatorio... (Enter para vincular sugerida)" 
                    class="w-full bg-slate-50 dark:bg-slate-950 border border-slate-200 dark:border-slate-700 rounded-xl pl-9 pr-3 py-2 text-xs font-medium text-slate-900 dark:text-white placeholder-slate-400 focus:outline-none focus:ring-2 focus:ring-indigo-500 focus:bg-white dark:focus:bg-slate-900 transition"
                  />
                </div>
                
                <label class="flex items-center gap-2 text-xs text-slate-700 dark:text-slate-300 font-semibold cursor-pointer shrink-0 bg-slate-100 dark:bg-slate-800 px-3 py-2 rounded-xl border border-slate-200 dark:border-slate-700 hover:bg-slate-200 dark:hover:bg-slate-700 transition">
                  <input type="checkbox" v-model="includePaidSurgeries" class="rounded text-indigo-600 focus:ring-indigo-500 cursor-pointer" />
                  <span>Incluir pagadas (verificación)</span>
                </label>
              </div>
            </div>

            <!-- Lista de Cirugías Pendientes y Pagadas Disponibles -->
            <div class="border border-slate-200 dark:border-slate-800 rounded-xl divide-y divide-slate-100 dark:divide-slate-800 max-h-52 overflow-y-auto scrollbar-thin bg-white dark:bg-slate-900">
              <div 
                v-for="surg in filteredAvailableSurgeries" 
                :key="surg.id" 
                :class="[
                  'p-3 flex flex-col sm:flex-row sm:items-center justify-between text-xs gap-2.5 transition-colors',
                  surg.esPagada || surg.estado === 'Pagado'
                    ? 'bg-emerald-50/40 dark:bg-emerald-955/20 hover:bg-emerald-50 dark:hover:bg-emerald-950/40 border-l-4 border-l-emerald-500'
                    : 'hover:bg-slate-50 dark:hover:bg-slate-800/60'
                ]"
              >
                <!-- Información Completa de Cirugía -->
                <div class="min-w-0 flex-1 space-y-1">
                  <div class="flex items-center gap-2 flex-wrap">
                    <span class="font-bold text-slate-900 dark:text-white text-xs">{{ surg.paciente }}</span>
                    <span class="inline-flex items-center gap-1 font-mono text-xs text-slate-600 dark:text-slate-300 bg-slate-100 dark:bg-slate-800 px-2 py-0.5 rounded-md font-medium">
                      <Calendar class="w-3 h-3 text-slate-400" />
                      {{ formatDate(surg.fecha_cirugia) }}
                    </span>
                    <!-- BADGE VISUAL DE CIRUGÍA YA PAGADA -->
                    <span 
                      v-if="surg.esPagada || surg.estado === 'Pagado'" 
                      class="px-2 py-0.5 rounded-md text-[11px] font-semibold bg-emerald-100 text-emerald-900 dark:bg-emerald-950 dark:text-emerald-200 border border-emerald-300 dark:border-emerald-700 inline-flex items-center gap-1"
                      title="Esta cirugía ya se encuentra abonada en el sistema. Disponible para verificación de comprobante."
                    >
                      <CheckCircle2 class="w-3 h-3 text-emerald-600" />
                      <span>Ya Pagada</span>
                    </span>
                  </div>
                  <div class="text-xs text-slate-600 dark:text-slate-400 font-normal leading-tight">
                    <span class="font-semibold text-slate-700 dark:text-slate-300">Médico:</span> {{ surg.medico || 'No especificado' }} 
                    <span class="text-slate-300 dark:text-slate-600 mx-1.5">|</span> 
                    <span class="font-semibold text-slate-700 dark:text-slate-300">Lugar:</span> {{ surg.lugar_cirugia || 'No especificado' }}
                  </div>
                </div>

                <!-- Botón de Vincular con ShimmerButton -->
                <ShimmerButton 
                  size="sm"
                  :variant="surg.esPagada || surg.estado === 'Pagado' ? 'outline' : 'primary'"
                  @click="addSurgeryToActiveDirect(surg)"
                  customClass="self-end sm:self-auto shrink-0"
                >
                  <Plus class="w-3.5 h-3.5 mr-0.5" />
                  <span>Vincular</span>
                  <span class="font-mono font-medium text-xs ml-1 opacity-90">
                    (${{ formatNumber(targetPreallocatedAmount > 0 ? targetPreallocatedAmount : (activeSaldoPendiente > 0 ? activeSaldoPendiente : surg.monto_a_pagar)) }})
                  </span>
                </ShimmerButton>
              </div>

              <div v-if="filteredAvailableSurgeries.length === 0" class="p-5 text-center text-xs text-slate-500 font-medium space-y-2">
                <p class="italic">No se encontraron cirugías {{ includePaidSurgeries ? '' : 'pendientes' }} para este profesional con el filtro introducido.</p>
                <div v-if="!showAllSurgeriesOverride" class="pt-1">
                  <button 
                    type="button" 
                    @click="showAllSurgeriesOverride = true" 
                    class="px-3 py-1.5 bg-indigo-50 hover:bg-indigo-100 text-indigo-700 dark:bg-indigo-950 dark:hover:bg-indigo-900 dark:text-indigo-300 font-semibold text-xs rounded-xl border border-indigo-200 dark:border-indigo-800 transition cursor-pointer active:scale-95"
                  >
                    Mostrar todas las cirugías disponibles sin filtrar por profesional
                  </button>
                </div>
              </div>
            </div>

          </div>

        </div>

        <!-- Footer Ultracompacto Slim con ShimmerButton -->
        <div class="pt-3 border-t border-slate-200 dark:border-slate-800 flex flex-col sm:flex-row items-center justify-between gap-3 shrink-0">
          <button 
            @click="showImputacionModal = false" 
            class="w-full sm:w-auto px-4 py-2 bg-slate-100 hover:bg-slate-200 dark:bg-slate-800 dark:hover:bg-slate-700 text-slate-700 dark:text-slate-300 font-semibold text-xs rounded-xl transition cursor-pointer text-center"
          >
            Guardar borrador y cerrar
          </button>

          <ShimmerButton 
            :variant="activeSaldoPendiente === 0 ? 'emerald' : 'primary'"
            :disabled="activeCirugias.length === 0 || isSubmitting"
            :loading="isSubmitting"
            @click="confirmarConciliacion"
            customClass="w-full sm:w-auto"
          >
            <CheckCircle2 class="w-4 h-4 mr-1.5" />
            <span>
              {{ isSubmitting ? 'Registrando...' : (activeSaldoPendiente === 0 ? 'Confirmar Conciliación ($0 exacto)' : `Confirmar Conciliación (Saldo Pendiente: $${formatNumber(activeSaldoPendiente)})`) }}
            </span>
          </ShimmerButton>
        </div>

      </div>
    </div>

    <!-- MODAL DE OBSERVACIONES E NOTAS INTERNAS -->
    <div v-if="showObservacionesModal && activeFile" class="fixed inset-0 z-50 bg-slate-950/60 backdrop-blur-xs flex items-center justify-center p-3 sm:p-4">
      <div class="bg-white dark:bg-slate-900 rounded-2xl border border-slate-200 dark:border-slate-800 max-w-md w-full p-4 sm:p-5 shadow-2xl space-y-3">
        <div class="flex items-center justify-between border-b border-slate-200 dark:border-slate-800 pb-2">
          <h3 class="font-extrabold text-xs sm:text-sm text-slate-900 dark:text-white flex items-center gap-1.5">
            <span>📝 Observaciones e Notas Internas</span>
          </h3>
          <button @click="showObservacionesModal = false" class="text-slate-500 hover:text-slate-700 text-sm font-bold p-1 shrink-0">✕</button>
        </div>

        <div class="space-y-1.5">
          <p class="text-[11px] text-slate-500 font-medium">
            Ingresá notas u observaciones internas para el comprobante <span class="font-bold text-slate-800 dark:text-slate-200">{{ activeFile.name }}</span>:
          </p>
          <textarea 
            v-model="activeFile.observaciones"
            @input="saveDraftDebounced"
            placeholder="Ej: Diferencia retenida por acuerdo previo / Queda saldo pendiente a favor..." 
            rows="4"
            class="w-full bg-slate-50 dark:bg-slate-950 border border-slate-300 dark:border-slate-700 rounded-xl p-3 text-xs font-bold focus:outline-none focus:ring-2 focus:ring-indigo-500"
          ></textarea>
        </div>

        <div class="flex justify-end pt-1">
          <button @click="showObservacionesModal = false" class="px-4 py-2 bg-indigo-600 hover:bg-indigo-700 text-white font-extrabold text-xs rounded-xl cursor-pointer">
            Guardar Nota
          </button>
        </div>
      </div>
    </div>

    <!-- MODAL BUSCADOR FLOTANTE DE INSTRUMENTADORES -->
    <div v-if="showInstSearchModal" class="fixed inset-0 z-50 bg-slate-950/60 backdrop-blur-xs flex items-center justify-center p-3 sm:p-4">
      <div class="bg-white dark:bg-slate-900 rounded-2xl border border-slate-200 dark:border-slate-800 max-w-lg w-full p-4 sm:p-5 shadow-2xl space-y-3 max-h-[90vh] flex flex-col">
        <div class="flex items-center justify-between border-b border-slate-200 dark:border-slate-800 pb-2.5 shrink-0">
          <div>
            <h3 class="font-extrabold text-xs sm:text-sm text-slate-900 dark:text-white">
              Asignar Instrumentador
            </h3>
            <p v-if="targetInstFile?.extractedData?.destinatario_nombre" class="text-xs text-slate-500 font-medium">
              Destinatario: <span class="font-bold text-slate-800 dark:text-slate-200">{{ targetInstFile.extractedData.destinatario_nombre }}</span>
            </p>
          </div>
          <button @click="showInstSearchModal = false" class="text-slate-500 hover:text-slate-700 text-sm font-bold p-1 shrink-0">✕</button>
        </div>

        <div class="relative shrink-0">
          <input 
            type="text" 
            v-model="instSearchQuery" 
            placeholder="🔍 Buscar por nombre o DNI..." 
            class="w-full bg-slate-50 dark:bg-slate-950 border border-slate-300 dark:border-slate-700 rounded-xl px-3.5 py-2 text-xs font-bold focus:outline-none focus:ring-2 focus:ring-indigo-500"
            ref="instSearchInputRef"
          />
        </div>

        <div class="overflow-y-auto divide-y divide-slate-100 dark:divide-slate-800 border border-slate-200 dark:border-slate-800 rounded-xl grow max-h-[50vh]">
          <div 
            v-for="inst in filteredInstrumentadoresOptions" 
            :key="inst.dni"
            @click="selectInstrumentadorFromModal(inst)"
            class="p-2.5 flex items-center justify-between hover:bg-indigo-50 dark:hover:bg-indigo-950/40 text-xs transition cursor-pointer group"
          >
            <div>
              <span class="font-extrabold text-slate-900 dark:text-white block group-hover:text-indigo-600 transition-colors">{{ inst.nombre }}</span>
              <span class="text-[10px] text-slate-500 font-mono">DNI: {{ inst.dni }}</span>
            </div>

            <button 
              type="button" 
              class="px-2.5 py-1 bg-slate-100 dark:bg-slate-800 group-hover:bg-indigo-600 text-slate-700 dark:text-slate-300 group-hover:text-white font-extrabold text-xs rounded-lg transition"
            >
              Seleccionar ➔
            </button>
          </div>

          <div v-if="filteredInstrumentadoresOptions.length === 0" class="p-5 text-center text-xs text-slate-500 font-semibold italic">
            No se encontraron instrumentadores coincidentes.
          </div>
        </div>

        <div class="pt-2 shrink-0 border-t border-slate-100 dark:border-slate-800 flex items-center justify-between">
          <label class="flex items-center gap-2 text-xs text-slate-700 dark:text-slate-300 font-bold cursor-pointer select-none">
            <input type="checkbox" v-model="rememberAccountRule" class="rounded text-indigo-600 border-slate-400 focus:ring-indigo-500" />
            <span>Recordar esta cuenta para el futuro</span>
          </label>

          <button @click="showInstSearchModal = false" class="px-3.5 py-1.5 bg-slate-100 dark:bg-slate-800 text-slate-800 dark:text-slate-200 font-bold text-xs rounded-xl cursor-pointer">
            Cancelar
          </button>
        </div>
      </div>
    </div>

    <!-- MODAL DE ADVERTENCIA: CIRUGÍAS CON IMPORTE $0 -->
    <div v-if="showZeroAmountModal" class="fixed inset-0 z-50 bg-slate-950/70 backdrop-blur-sm flex items-center justify-center p-3 sm:p-4 animate-in fade-in duration-150">
      <div class="bg-white dark:bg-slate-900 rounded-2xl border border-amber-300 dark:border-amber-700/60 max-w-lg w-full p-5 sm:p-6 shadow-2xl space-y-4">
        
        <!-- Cabecera Alerta -->
        <div class="flex items-start gap-3">
          <div class="w-10 h-10 rounded-xl bg-amber-100 dark:bg-amber-950/60 border border-amber-300 dark:border-amber-800 flex items-center justify-center shrink-0 text-xl">
            ⚠️
          </div>
          <div>
            <h3 class="font-black text-sm sm:text-base text-slate-900 dark:text-white">
              ¿Confirmar cirugías con importe $0?
            </h3>
            <p class="text-xs text-slate-500 dark:text-slate-400 mt-0.5">
              Se detectaron <span class="font-bold text-amber-600 dark:text-amber-400">{{ zeroAmountSurgeriesList.length }} cirugía(s)</span> vinculadas con monto <span class="font-mono font-bold">$0</span>.
            </p>
          </div>
        </div>

        <!-- Explicación de Riesgo -->
        <div class="p-3 bg-amber-50 dark:bg-amber-950/30 rounded-xl border border-amber-200 dark:border-amber-900/40 text-xs text-amber-900 dark:text-amber-300 space-y-1">
          <p class="font-bold">🚨 Impacto en el sistema:</p>
          <p class="text-[11px] leading-relaxed">
            Si confirmás con valor $0, estas cirugías quedarán marcadas en la base de datos como <span class="font-bold underline">"Pagadas"</span> y desaparecerán de las pendientes de cobro sin haber recibido liquidación económica.
          </p>
        </div>

        <!-- Lista de Cirugías con $0 -->
        <div class="border border-slate-200 dark:border-slate-800 rounded-xl overflow-hidden max-h-36 overflow-y-auto divide-y divide-slate-100 dark:divide-slate-800 text-xs">
          <div 
            v-for="s in zeroAmountSurgeriesList" 
            :key="s.id"
            class="p-2.5 px-3 flex items-center justify-between bg-slate-50/50 dark:bg-slate-950/30"
          >
            <div>
              <span class="font-black text-slate-800 dark:text-slate-200 block">{{ s.paciente || 'Paciente sin nombre' }}</span>
              <span class="text-[10px] text-slate-500 font-mono">Cirugía: {{ s.fecha_cirugia || 'N/A' }} · Dr. {{ s.medico || 'N/A' }}</span>
            </div>
            <span class="px-2 py-0.5 rounded-md font-mono font-black text-xs bg-amber-100 text-amber-800 dark:bg-amber-900 dark:text-amber-200">
              $0
            </span>
          </div>
        </div>

        <!-- Acciones Claras -->
        <div class="pt-2 flex flex-col gap-2">
          <button 
            type="button" 
            @click="handleConfirmExcludeZero"
            class="w-full py-2.5 px-4 bg-emerald-600 hover:bg-emerald-700 text-white font-black text-xs rounded-xl shadow-md transition cursor-pointer text-center"
          >
            🛡️ Excluir las de $0 y confirmar solo con monto > $0 (Recomendado)
          </button>

          <div class="flex items-center gap-2">
            <button 
              type="button" 
              @click="showZeroAmountModal = false"
              class="flex-1 py-2 px-3 bg-slate-100 hover:bg-slate-200 dark:bg-slate-800 dark:hover:bg-slate-700 text-slate-700 dark:text-slate-300 font-bold text-xs rounded-xl transition cursor-pointer"
            >
              Volver y ajustar montos
            </button>

            <button 
              type="button" 
              @click="handleConfirmAllowZero"
              class="py-2 px-3 bg-slate-200 hover:bg-amber-600 hover:text-white dark:bg-slate-800 dark:hover:bg-amber-600 text-slate-600 dark:text-slate-400 font-bold text-xs rounded-xl transition cursor-pointer"
              title="Confirmar incluyendo las de $0 como pagadas"
            >
              Confirmar igualmente con $0
            </button>
          </div>
        </div>

      </div>
    </div>

    <!-- MODAL DE COMPARATIVA Y DETALLES DEL LOTE (LIBRO MAYOR VS ABONADO) -->
    <div v-if="showDetalleLoteModal && selectedLoteDetalle" class="fixed inset-0 z-50 bg-slate-950/75 backdrop-blur-sm flex items-center justify-center p-2 sm:p-4 animate-in fade-in duration-150">
      <div class="bg-white dark:bg-slate-900 rounded-2xl border border-indigo-200 dark:border-indigo-900/60 max-w-3xl w-full p-4 sm:p-6 shadow-2xl space-y-4 max-h-[92vh] flex flex-col">
        
        <!-- Header del Modal -->
        <div class="flex items-center justify-between border-b border-slate-200 dark:border-slate-800 pb-3 shrink-0">
          <div>
            <div class="flex items-center gap-2">
              <h3 class="font-black text-sm sm:text-base text-slate-950 dark:text-white flex items-center gap-1.5">
                <span>📊 Comparativa: {{ selectedLoteDetalle.title }}</span>
              </h3>
              <span class="px-2 py-0.5 rounded-full text-[10px] font-black bg-indigo-100 text-indigo-800 dark:bg-indigo-950 dark:text-indigo-300 border border-indigo-200 dark:border-indigo-800">
                {{ selectedLoteDetalle.ordenes.length }} liquidaciones
              </span>
            </div>
            <p class="text-xs text-slate-500 dark:text-slate-400 mt-0.5">
              Auditoría y conciliación cruzada de transferencias contra la planilla de Libro Mayor (ERP).
            </p>
          </div>
          <button @click="showDetalleLoteModal = false" class="text-slate-400 hover:text-slate-600 dark:hover:text-slate-200 text-lg font-black p-1 shrink-0 cursor-pointer">
            ✕
          </button>
        </div>

        <!-- 4 KPIs Comparativos -->
        <div class="grid grid-cols-2 sm:grid-cols-4 gap-2 shrink-0">
          <div class="p-3 bg-slate-50 dark:bg-slate-950/50 rounded-xl border border-slate-200 dark:border-slate-800 text-center">
            <span class="text-[9px] font-black text-slate-500 uppercase block">PERÍODO ERP</span>
            <span class="text-xs font-black text-slate-900 dark:text-white mt-0.5 block truncate" :title="selectedLoteDetalle.periodoLibroMayor || 'N/A'">
              {{ selectedLoteDetalle.periodoLibroMayor || 'N/A' }}
            </span>
          </div>

          <div class="p-3 bg-slate-50 dark:bg-slate-950/50 rounded-xl border border-slate-200 dark:border-slate-800 text-center">
            <span class="text-[9px] font-black text-slate-500 uppercase block">LIBRO MAYOR (ERP)</span>
            <span class="text-xs font-black text-slate-800 dark:text-slate-200 mt-0.5 block font-mono">
              ${{ formatNumber(selectedLoteDetalle.montoErp) }}
            </span>
          </div>

          <div class="p-3 bg-indigo-50/60 dark:bg-indigo-950/40 rounded-xl border border-indigo-200 dark:border-indigo-800 text-center">
            <span class="text-[9px] font-black text-indigo-700 dark:text-indigo-400 uppercase block">ABONADO GESTIÓN IQ</span>
            <span class="text-xs font-black text-indigo-700 dark:text-indigo-300 mt-0.5 block font-mono">
              ${{ formatNumber(selectedLoteDetalle.totalMonto) }}
            </span>
          </div>

          <div class="p-3 rounded-xl border text-center" :class="Math.abs(selectedLoteDetalle.diferenciaMonto) < 0.01 ? 'bg-emerald-50 dark:bg-emerald-950/40 border-emerald-200 dark:border-emerald-800' : 'bg-amber-50 dark:bg-amber-950/40 border-amber-200 dark:border-amber-800'">
            <span class="text-[9px] font-black uppercase block" :class="Math.abs(selectedLoteDetalle.diferenciaMonto) < 0.01 ? 'text-emerald-700 dark:text-emerald-400' : 'text-amber-700 dark:text-amber-400'">DIFERENCIA NETA</span>
            <span class="text-xs font-black mt-0.5 block font-mono" :class="Math.abs(selectedLoteDetalle.diferenciaMonto) < 0.01 ? 'text-emerald-700 dark:text-emerald-300' : 'text-amber-700 dark:text-amber-300'">
              {{ Math.abs(selectedLoteDetalle.diferenciaMonto) < 0.01 ? '$0,00' : `${selectedLoteDetalle.diferenciaMonto > 0 ? '+' : '-'}$${formatNumber(Math.abs(selectedLoteDetalle.diferenciaMonto))}` }}
            </span>
          </div>
        </div>

        <!-- Explicación del Motivo / Observaciones -->
        <div class="p-3 bg-slate-50 dark:bg-slate-950/60 rounded-xl border border-slate-200 dark:border-slate-800 text-xs shrink-0 flex items-start gap-2">
          <span class="text-base shrink-0">📌</span>
          <div>
            <span class="font-extrabold text-slate-800 dark:text-slate-200 block">Motivo / Auditoría del Lote:</span>
            <span class="text-[11px] text-slate-600 dark:text-slate-400 mt-0.5 block">
              {{ selectedLoteDetalle.motivoDiferencia }}
            </span>
          </div>
        </div>

        <!-- Tabla Desglose de Órdenes en este Lote -->
        <div class="grow overflow-hidden flex flex-col border border-slate-200 dark:border-slate-800 rounded-xl">
          <div class="p-2.5 bg-slate-100 dark:bg-slate-800 font-extrabold text-[11px] text-slate-700 dark:text-slate-300 flex items-center justify-between shrink-0">
            <span>Órdenes Liquidadas ({{ selectedLoteDetalle.ordenes.length }})</span>
            <span class="text-[10px] text-slate-500 font-mono">Emitido: {{ formatDate(selectedLoteDetalle.fecha) }}</span>
          </div>

          <div class="overflow-y-auto divide-y divide-slate-100 dark:divide-slate-800 text-xs">
            <div 
              v-for="orden in selectedLoteDetalle.ordenes" 
              :key="`modal-op-${orden.id}`"
              class="p-3 hover:bg-slate-50 dark:hover:bg-slate-800/50 transition flex items-center justify-between gap-3"
            >
              <div>
                <div class="flex items-center gap-2">
                  <span class="font-mono font-black text-indigo-600 dark:text-indigo-400 text-xs">OP-{{ orden.id }}</span>
                  <span class="font-extrabold text-slate-900 dark:text-white text-xs">
                    {{ formatInstrumentadorNames(orden.instrumentadores_nombres) }}
                  </span>
                </div>
                <div class="text-[10px] text-slate-500 font-mono mt-0.5">
                  DNI: {{ formatInstrumentadorDnis(orden.instrumentadores_dnis) }} · {{ orden.notas ? orden.notas.slice(0, 60) + '...' : 'Comprobante liquidado' }}
                </div>
              </div>

              <div class="flex items-center gap-2 shrink-0">
                <span class="font-mono font-black text-slate-900 dark:text-white text-xs">
                  ${{ formatNumber(orden.monto_total_general || orden.monto_total || orden.monto || 0) }}
                </span>
                <button 
                  @click="downloadIndividualOrderPdf(orden)"
                  :disabled="loadingPdfOrdenId === orden.id"
                  class="px-2 py-1 bg-indigo-50 hover:bg-indigo-100 dark:bg-indigo-950 text-indigo-700 dark:text-indigo-300 rounded-lg text-[10px] font-bold transition cursor-pointer"
                  title="Descargar PDF"
                >
                  📄
                </button>
              </div>
            </div>
          </div>
        </div>

        <!-- Footer -->
        <div class="flex justify-end pt-1 shrink-0 border-t border-slate-100 dark:border-slate-800">
          <button @click="showDetalleLoteModal = false" class="px-4 py-2 bg-indigo-600 hover:bg-indigo-700 text-white font-extrabold text-xs rounded-xl shadow-md transition cursor-pointer">
            Cerrar Detalles
          </button>
        </div>

      </div>
    </div>

    <!-- MODAL DE PREVISUALIZACIÓN Y ZOOM DE COMPROBANTE -->
    <div 
      v-if="showComprobanteViewerModal && selectedPreviewFile" 
      class="fixed inset-0 z-50 bg-slate-955/90 dark:bg-slate-955/95 backdrop-blur-md flex flex-col justify-between p-2 sm:p-4 animate-in fade-in duration-150 select-none"
      @keydown.stop
    >
      <!-- BARRA SUPERIOR DE HERRAMIENTAS Y ZOOM -->
      <div class="bg-slate-900/90 border border-slate-800 text-white rounded-2xl p-2.5 px-4 flex items-center justify-between flex-wrap gap-2 shadow-2xl shrink-0">
        <!-- Información del Archivo -->
        <div class="flex items-center gap-2 max-w-sm truncate">
          <span class="text-xl">📄</span>
          <div>
            <h3 class="text-xs font-black text-white truncate max-w-[220px]" :title="selectedPreviewFile.name">
              {{ selectedPreviewFile.name }}
            </h3>
            <p class="text-[10px] text-slate-400 font-mono">
              {{ selectedPreviewFile.size ? (selectedPreviewFile.size / 1024).toFixed(1) + ' KB' : 'Comprobante' }} · {{ selectedPreviewFile.type || 'Archivo' }}
            </p>
          </div>
        </div>

        <!-- Barra de Controles de Zoom -->
        <div class="flex items-center gap-1.5 bg-slate-800/90 p-1 rounded-xl border border-slate-700">
          <button 
            @click="zoomOut" 
            :disabled="zoomScale <= 0.5"
            class="w-8 h-8 rounded-lg bg-slate-700 hover:bg-slate-600 disabled:opacity-40 text-white font-black text-sm flex items-center justify-center transition cursor-pointer"
            title="Alejar (-)"
          >
            🔍-
          </button>

          <span class="w-14 text-center font-mono font-black text-xs text-indigo-300">
            {{ Math.round(zoomScale * 100) }}%
          </span>

          <button 
            @click="zoomIn" 
            :disabled="zoomScale >= 4"
            class="w-8 h-8 rounded-lg bg-slate-700 hover:bg-slate-600 disabled:opacity-40 text-white font-black text-sm flex items-center justify-center transition cursor-pointer"
            title="Acercar (+)"
          >
            🔍+
          </button>

          <span class="text-slate-600 mx-0.5">|</span>

          <button 
            @click="resetZoom" 
            class="px-2.5 py-1.5 rounded-lg bg-slate-700 hover:bg-slate-600 text-slate-200 font-bold text-xs flex items-center gap-1 transition cursor-pointer"
            title="Restablecer a 100%"
          >
            <span>↺ 100%</span>
          </button>

          <button 
            @click="rotateComprobante" 
            class="px-2.5 py-1.5 rounded-lg bg-slate-700 hover:bg-slate-600 text-slate-200 font-bold text-xs flex items-center gap-1 transition cursor-pointer"
            title="Rotar 90°"
          >
            <span>🔄 Rotar</span>
          </button>

          <button 
            @click="openInNewTab" 
            class="px-2.5 py-1.5 rounded-lg bg-indigo-600 hover:bg-indigo-500 text-white font-bold text-xs flex items-center gap-1 transition cursor-pointer"
            title="Abrir en pestaña nueva"
          >
            <span>🔗 Pestaña</span>
          </button>
        </div>

        <!-- Botón Cerrar -->
        <button 
          @click="closeComprobanteModal" 
          class="w-8 h-8 rounded-xl bg-slate-800 hover:bg-red-600 text-slate-300 hover:text-white font-bold text-sm flex items-center justify-center transition cursor-pointer shrink-0"
          title="Cerrar (Esc)"
        >
          ✕
        </button>
      </div>

      <!-- ÁREA PRINCIPAL DE VISUALIZACIÓN CON DRAG & ZOOM -->
      <div 
        class="grow relative my-2 overflow-hidden rounded-2xl bg-slate-950 border border-slate-800 flex items-center justify-center cursor-grab active:cursor-grabbing"
        @wheel="handleWheelZoom"
        @mousedown="handlePanStart"
        @mousemove="handlePanMove"
        @mouseup="handlePanEnd"
        @mouseleave="handlePanEnd"
      >
        <!-- Si es Imagen -->
        <template v-if="isImageFile(selectedPreviewFile)">
          <div 
            class="transition-transform duration-75 ease-out origin-center max-w-full max-h-full flex items-center justify-center p-4"
            :style="{
              transform: `translate(${panPosition.x}px, ${panPosition.y}px) scale(${zoomScale}) rotate(${zoomRotation}deg)`
            }"
          >
            <img 
              :src="getComprobanteFileUrl(selectedPreviewFile)" 
              :alt="selectedPreviewFile.name"
              class="max-w-[85vw] max-h-[72vh] object-contain rounded-lg shadow-2xl pointer-events-none select-none"
            />
          </div>
        </template>

        <!-- Si es PDF -->
        <template v-else-if="isPdfFile(selectedPreviewFile)">
          <div 
            class="w-full h-full p-2 flex items-center justify-center"
            :style="{
              transform: `scale(${zoomScale}) rotate(${zoomRotation}deg)`,
              transformOrigin: 'center center'
            }"
          >
            <iframe 
              :src="getComprobanteFileUrl(selectedPreviewFile)" 
              class="w-full h-full rounded-xl border border-slate-800 shadow-2xl bg-white"
              title="Vista previa del PDF"
            ></iframe>
          </div>
        </template>

        <!-- Fallback si formato indeterminado -->
        <template v-else>
          <div 
            class="transition-transform duration-75 ease-out origin-center max-w-full max-h-full flex items-center justify-center p-4"
            :style="{
              transform: `translate(${panPosition.x}px, ${panPosition.y}px) scale(${zoomScale}) rotate(${zoomRotation}deg)`
            }"
          >
            <img 
              :src="getComprobanteFileUrl(selectedPreviewFile)" 
              :alt="selectedPreviewFile.name"
              class="max-w-[85vw] max-h-[72vh] object-contain rounded-lg shadow-2xl pointer-events-none select-none"
            />
          </div>
        </template>
      </div>

      <!-- BARRA INFERIOR DE AYUDA RÁPIDA -->
      <div class="bg-slate-900/90 border border-slate-800 text-slate-400 rounded-xl px-4 py-1.5 text-[11px] font-mono flex items-center justify-between shrink-0">
        <div class="flex items-center gap-3">
          <span>💡 Rueda del ratón: Zoom</span>
          <span>·</span>
          <span>Clic y arrastrar: Desplazar</span>
          <span>·</span>
          <span>Esc: Cerrar</span>
        </div>
        <div class="text-indigo-400 font-bold">
          GESTIÓN IQ · Visor de Comprobantes
        </div>
      </div>
    </div>

  </div>
</template>

<script setup>
import { ref, computed, onMounted, onUnmounted, nextTick } from 'vue';
import { onClickOutside } from '@vueuse/core';
import { supabase } from '../../services/supabase';
import { useToast } from 'vue-toastification';
import { useOrdenDePagoPDF } from '../../composables/useOrdenDePagoPDF';
import { formatDate } from '../../utils/reportMapper';
import { parsearComprobanteBancarioTexto, findExactSurgerySubset, parseImporteMonetario } from '../../utils/bancosArgentinosParser';
import * as XLSX from 'xlsx';
import jsPDF from 'jspdf';
import 'jspdf-autotable';
import { notificarComprobanteAInstrumentador, notificarLoteComprobantes } from '../../services/comprobanteNotificationService';

// ICONOS LUCIDE
import {
  UploadCloud,
  FileText,
  FileSpreadsheet,
  FolderOpen,
  FolderClock,
  Sparkles,
  History,
  CheckCircle2,
  AlertTriangle,
  AlertCircle,
  Clock,
  Save,
  RefreshCw,
  Eye,
  Trash2,
  ArrowRight,
  Plus,
  ChevronDown,
  Paperclip,
  ShieldCheck,
  Search,
  X,
  Percent,
  Coins,
  User,
  Calendar,
  StickyNote,
  Check
} from 'lucide-vue-next';

// COMPONENTES UI ANIMADOS (ANIMATE UI)
import {
  SlidingNumber,
  ShimmerButton,
  GlowCard,
  AnimatedBadge,
  MorphingTabs,
  GlassModal
} from '../../components/ui';

const { generatePDF } = useOrdenDePagoPDF();

const LOCAL_STORAGE_DRAFT_KEY = 'giq_conciliacion_draft_v1';

const toast = useToast();
const fileInputRef = ref(null);
const excelInputRef = ref(null);
const instSearchInputRef = ref(null);
const isDragging = ref(false);
const isSubmitting = ref(false);
const isLibroMayorSkipped = ref(false);

const isNuevaMenuOpen = ref(false);
const nuevaConciliacionMenuRef = ref(null);
onClickOutside(nuevaConciliacionMenuRef, () => { isNuevaMenuOpen.value = false; });

const iniciarNuevaConciliacion = (tipo = 'comprobantes') => {
  isNuevaMenuOpen.value = false;
  if (tipo === 'excel') {
    excelInputRef.value?.click();
  } else {
    triggerFileInput();
  }
};

const activeMainTab = ref('conciliador'); // 'conciliador' | 'historial' | 'ossum'
const ossumLoading = ref(false);
const ossumWarning = ref('');
const ossumLiquidaciones = ref([]);
const ossumFilters = ref({
  numero: '',
  lote: '',
  state: 'Confirmada',
  from: '',
  to: '',
});

const fetchOssumLiquidaciones = async () => {
  ossumLoading.value = true;
  ossumWarning.value = '';
  try {
    const { data, error } = await supabase.functions.invoke('ossum-liquidaciones', {
      body: {
        numero: ossumFilters.value.numero || undefined,
        lote: ossumFilters.value.lote || undefined,
        state: ossumFilters.value.state || 'Confirmada',
        from: ossumFilters.value.from || undefined,
        to: ossumFilters.value.to || undefined,
        take: 50,
      },
    });
    if (error) throw error;
    if (data?.warning) ossumWarning.value = data.warning;
    ossumLiquidaciones.value = Array.isArray(data?.data?.items) ? data.data.items : [];
  } catch (err) {
    ossumWarning.value = err.message || 'No se pudo consultar OSSUM COR.';
    ossumLiquidaciones.value = [];
  } finally {
    ossumLoading.value = false;
  }
};

const switchToOssumTab = () => {
  activeMainTab.value = 'ossum';
  if (ossumLiquidaciones.value.length === 0) {
    fetchOssumLiquidaciones();
  }
};

const findReceiptMatchForOssumLiq = (liq) => {
  if (!liq || String(liq.state || '').toLowerCase() === 'anulada') return null;
  const cuitDigits = String(liq.cuit || '').replace(/\D/g, '');
  const cbuDigits = String(liq.cbu || '').replace(/\D/g, '');
  const aliasNorm = String(liq.alias || '').trim().toLowerCase();
  const liqNum = String(liq.numero || '').trim().toUpperCase();

  return files.value.find((f) => {
    if (f.status !== 'success' || !f.extractedData) return false;
    const extCuit = String(f.extractedData.destinatario_cuit_cuil || '').replace(/\D/g, '');
    const extCbuAliasRaw = String(f.extractedData.destinatario_cbu_alias || '').trim();
    const extCbuDigits = extCbuAliasRaw.replace(/\D/g, '');
    const extAliasNorm = extCbuAliasRaw.toLowerCase();
    const obsText = String(f.extractedData.concepto || f.extractedData.referencia || '').toUpperCase();

    if (liqNum && obsText.includes(liqNum)) return true;
    if (cuitDigits && extCuit && cuitDigits === extCuit) return true;
    if (cbuDigits && extCbuDigits.length >= 20 && cbuDigits === extCbuDigits) return true;
    if (aliasNorm && extAliasNorm && aliasNorm === extAliasNorm) return true;
    return false;
  }) || null;
};
const historialConciliaciones = ref([]);
const historialSearchQuery = ref('');
const isHistorialLoading = ref(false);

const saveStatus = ref('saved'); // 'saved' | 'saving'
const hasPendingDraftBanner = ref(false);
const isDraftRestored = ref(false);
const pendingDraftDate = ref('');
const pendingDraftFilesCount = ref(0);
const pendingDraftData = ref(null);

const inFlightHashes = new Set();

const files = ref([]);
const activeFileId = ref(null);

const libroMayorSummary = ref(null);
const libroMayorFileName = ref('');
const libroMayorPeriodo = ref('');

const instrumentadoresOptions = ref([]);
const allPendingSurgeries = ref([]);
const includePaidSurgeries = ref(false);
const showAllSurgeriesOverride = ref(false);

// MODALES FLOTANTES
const showImputacionModal = ref(false);
const showObservacionesModal = ref(false);
const showInstSearchModal = ref(false);
const showZeroAmountModal = ref(false);
const showDetalleLoteModal = ref(false);
const selectedLoteDetalle = ref(null);
const zeroAmountSurgeriesList = ref([]);
const instSearchQuery = ref('');
const targetInstFile = ref(null);
const rememberAccountRule = ref(true);

// METADATOS Y AUDITORÍA DE LIBROS MAYORES POR LOTE / FECHA
const libroMayorMetaMap = {
  '2026-09-15': {
    periodo: '11/09/2026 al 13/09/2026',
    montoErp: 1617200,
    montoInstrumentadores: 1617200,
    motivo: 'Cuadrado exacto · 20 transferencias liquidadas al 100%',
    estado: 'cuadrado'
  },
  '2026-09-09': {
    periodo: '04/09/2026',
    montoErp: 920990,
    montoInstrumentadores: 880990,
    motivo: 'Diferencia -$40.000 por honorarios médico Dr. Civetta Jorge Luis (médico)',
    estado: 'ajustado'
  },
  '2026-09-08': {
    periodo: '28/08/2026 al 29/08/2026',
    montoErp: 1342480,
    montoInstrumentadores: 1342480,
    motivo: 'Cuadrado exacto · 15 liquidaciones regulares',
    estado: 'cuadrado'
  },
  '2026-08-25': {
    periodo: '22/08/2026 (+ Regularización)',
    montoErp: 1384826.62,
    montoInstrumentadores: 1384826.62,
    motivo: 'Diferencia +$541.151,62 por regularización especial de 6 cirugías de Nelson González',
    estado: 'ajustado'
  }
};

const openDetalleLoteModal = (group) => {
  selectedLoteDetalle.value = group;
  showDetalleLoteModal.value = true;
};

// VISOR DE COMPROBANTES Y CONTROLES DE ZOOM
const showComprobanteViewerModal = ref(false);
const selectedPreviewFile = ref(null);
const zoomScale = ref(1);
const zoomRotation = ref(0);
const panPosition = ref({ x: 0, y: 0 });
const isPanning = ref(false);
const panStart = ref({ x: 0, y: 0 });

const getComprobanteFileUrl = (item) => {
  if (!item) return '';
  if (item.rawFile) {
    if (!item._objectUrl) {
      item._objectUrl = URL.createObjectURL(item.rawFile);
    }
    return item._objectUrl;
  }
  if (item.previewUrl) return item.previewUrl;
  if (item.fileBase64) {
    const mime = item.type || (item.name?.toLowerCase().endsWith('.pdf') ? 'application/pdf' : 'image/jpeg');
    return `data:${mime};base64,${item.fileBase64}`;
  }
  if (item.uploadedObjectKey) {
    const r2Url = import.meta.env.VITE_R2_PUBLIC_URL;
    return `${r2Url}/${item.uploadedObjectKey}`;
  }
  return '';
};

const isImageFile = (item) => {
  if (!item) return false;
  if (item.type && item.type.startsWith('image/')) return true;
  const name = item.name ? item.name.toLowerCase() : '';
  return name.endsWith('.jpg') || name.endsWith('.jpeg') || name.endsWith('.png') || name.endsWith('.webp') || name.endsWith('.gif');
};

const isPdfFile = (item) => {
  if (!item) return false;
  if (item.type === 'application/pdf') return true;
  const name = item.name ? item.name.toLowerCase() : '';
  return name.endsWith('.pdf');
};

const openComprobanteModal = async (item) => {
  if (!item) return;
  if (item.rawFile && !item.fileBase64) {
    try {
      item.fileBase64 = await fileToBase64(item.rawFile);
    } catch (e) {
      console.warn("No se pudo leer base64 para previsualización:", e);
    }
  }
  selectedPreviewFile.value = item;
  zoomScale.value = 1;
  zoomRotation.value = 0;
  panPosition.value = { x: 0, y: 0 };
  showComprobanteViewerModal.value = true;
};

const closeComprobanteModal = () => {
  showComprobanteViewerModal.value = false;
  selectedPreviewFile.value = null;
  zoomScale.value = 1;
  zoomRotation.value = 0;
  panPosition.value = { x: 0, y: 0 };
};

const zoomIn = () => {
  zoomScale.value = Math.min(zoomScale.value + 0.25, 4);
};

const zoomOut = () => {
  zoomScale.value = Math.max(zoomScale.value - 0.25, 0.5);
};

const resetZoom = () => {
  zoomScale.value = 1;
  zoomRotation.value = 0;
  panPosition.value = { x: 0, y: 0 };
};

const rotateComprobante = () => {
  zoomRotation.value = (zoomRotation.value + 90) % 360;
};

const handleWheelZoom = (e) => {
  e.preventDefault();
  if (e.deltaY < 0) {
    zoomIn();
  } else {
    zoomOut();
  }
};

const handlePanStart = (e) => {
  if (zoomScale.value <= 1) return;
  isPanning.value = true;
  panStart.value = {
    x: e.clientX - panPosition.value.x,
    y: e.clientY - panPosition.value.y
  };
};

const handlePanMove = (e) => {
  if (!isPanning.value) return;
  panPosition.value = {
    x: e.clientX - panStart.value.x,
    y: e.clientY - panStart.value.y
  };
};

const handlePanEnd = () => {
  isPanning.value = false;
};

const openInNewTab = () => {
  const url = getComprobanteFileUrl(selectedPreviewFile.value);
  if (!url) {
    toast.error("No se pudo obtener el archivo para abrir.");
    return;
  }
  const win = window.open();
  if (win) {
    win.document.write(`<iframe src="${url}" frameborder="0" style="border:0; top:0px; left:0px; bottom:0px; right:0px; width:100%; height:100%;" allowfullscreen></iframe>`);
  }
};

const surgerySearchQuery = ref('');
const targetPreallocatedAmount = ref(0);

const reconciliationsMap = ref({});

const formatNumber = (val) => {
  if (val === null || val === undefined) return '0,00';
  const num = typeof val === 'number' ? val : parseFloat(val);
  if (isNaN(num)) return '0,00';
  return num.toLocaleString('es-AR', { minimumFractionDigits: 2, maximumFractionDigits: 2 });
};

const activeFile = computed(() => files.value.find(f => f.id === activeFileId.value));

const autoResolvedFiles = computed(() => {
  return files.value.filter(f => f.status === 'success' && f.matchedInstrumentador);
});

const unresolvedFiles = computed(() => {
  return files.value.filter(f => f.status === 'success' && !f.matchedInstrumentador);
});

const autoConciliadosCount = computed(() => autoResolvedFiles.value.length);
const excepcionesCount = computed(() => unresolvedFiles.value.length);

const totalMontoEsperadoERP = computed(() => {
  if (!libroMayorSummary.value) return 0;
  return libroMayorSummary.value.reduce((sum, item) => sum + item.totalEsperado, 0);
});

const activeTransferMonto = computed(() => {
  return Number(activeFile.value?.extractedData?.monto_transferido) || 0;
});

const activeErpMatchItem = computed(() => {
  if (!libroMayorSummary.value || !activeFile.value?.matchedInstrumentador) return null;
  const targetDni = activeFile.value.matchedInstrumentador.dni;
  const targetName = activeFile.value.matchedInstrumentador.nombre?.toLowerCase();

  return libroMayorSummary.value.find(item => 
    (item.instrumentadorDni && item.instrumentadorDni === targetDni) ||
    (item.instrumentadorNombre && item.instrumentadorNombre.toLowerCase().includes(targetName))
  );
});

const activeErpLiquidaciones = computed(() => {
  return Array.isArray(activeErpMatchItem.value?.liquidaciones)
    ? activeErpMatchItem.value.liquidaciones
    : [];
});

const activeCirugias = computed(() => {
  if (!activeFileId.value) return [];
  return reconciliationsMap.value[activeFileId.value]?.cirugias || [];
});

const activeAsignadoMonto = computed(() => {
  return activeCirugias.value.reduce((sum, item) => sum + (Number(item.parte1) || 0), 0);
});

const activeSaldoPendiente = computed(() => {
  return activeTransferMonto.value - activeAsignadoMonto.value;
});

const setHalfPreallocatedAmount = () => {
  const base = activeSaldoPendiente.value > 0 ? activeSaldoPendiente.value : activeTransferMonto.value;
  targetPreallocatedAmount.value = Math.round(base / 2);
  toast.info(`Monto sugerido configurado al 50% ($${formatNumber(targetPreallocatedAmount.value)}). Haz clic en "+ Vincular" en la cirugía deseada.`);
};

const setFullPreallocatedAmount = () => {
  const base = activeSaldoPendiente.value > 0 ? activeSaldoPendiente.value : activeTransferMonto.value;
  targetPreallocatedAmount.value = base;
  toast.info(`Monto sugerido configurado al 100% ($${formatNumber(targetPreallocatedAmount.value)}).`);
};



const cleanStr = (str) => {
  if (!str) return '';
  return String(str)
    .toLowerCase()
    .trim()
    .normalize("NFD")
    .replace(/[\u0300-\u036f]/g, "");
};

const cleanDni = (val) => {
  if (!val) return '';
  return String(val).replace(/\D/g, '');
};

const isSurgeryMatch = (surg, matchedInst) => {
  if (!matchedInst) return true;

  const targetDniClean = cleanDni(matchedInst.dni);
  const surgDniClean = cleanDni(surg.instrumentador_dni);

  // 1. Si ambos tienen DNI numérico válido y no es 'erp-match', comparar DNI
  if (targetDniClean && surgDniClean && matchedInst.dni !== 'erp-match') {
    if (targetDniClean === surgDniClean) return true;
  }

  // 2. Coincidencia por nombre (si DNI no coincidió o es 'erp-match' o no existe DNI)
  const targetName = cleanStr(matchedInst.nombre);
  const surgName = cleanStr(surg.instrumentador_nombre || surg.instrumentador_completado || surg.instrumentador);

  if (!targetName || !surgName) {
    return Boolean(targetDniClean && surgDniClean && targetDniClean === surgDniClean);
  }

  // Coincidencia directa subcadena (ej: "fleitas gaona marisel" vs "fleitas gaona ma...")
  if (surgName.includes(targetName) || targetName.includes(surgName)) {
    return true;
  }

  // Coincidencia por palabras/tokens (ej: coincide "fleitas" y "gaona")
  const targetTokens = targetName.split(/\s+/).filter(t => t.length >= 3);
  const surgTokens = surgName.split(/\s+/).filter(t => t.length >= 3);

  if (targetTokens.length > 0 && surgTokens.length > 0) {
    const matchingTokens = targetTokens.filter(tToken =>
      surgTokens.some(sToken => sToken.includes(tToken) || tToken.includes(sToken))
    );
    if (targetTokens.length === 1 && matchingTokens.length >= 1) return true;
    if (targetTokens.length > 1 && matchingTokens.length >= 2) return true;
    if (targetTokens.length > 1 && matchingTokens.length >= 1 && surgTokens.length === 1) return true;
  }

  return false;
};

const filteredAvailableSurgeries = computed(() => {
  const allSurgeries = allPendingSurgeries.value || [];
  const alreadyLinkedIds = new Set(activeCirugias.value.map(c => c.id));

  let available = allSurgeries.filter(surg => {
    if (alreadyLinkedIds.has(surg.id)) return false;
    if (!includePaidSurgeries.value && (surg.esPagada || surg.estado === 'Pagado')) return false;
    return true;
  });

  if (surgerySearchQuery.value.trim()) {
    const q = cleanStr(surgerySearchQuery.value);
    return available.filter(surg => {
      const paciente = cleanStr(surg.paciente);
      const medico = cleanStr(surg.medico);
      const lugar = cleanStr(surg.lugar_cirugia);
      const idCx = cleanStr(surg.id_cirugia || surg.id);
      const instName = cleanStr(surg.instrumentador_nombre || surg.instrumentador_completado || surg.instrumentador);

      return (
        paciente.includes(q) ||
        medico.includes(q) ||
        lugar.includes(q) ||
        idCx.includes(q) ||
        instName.includes(q)
      );
    });
  }

  if (showAllSurgeriesOverride.value) {
    return available;
  }

  if (activeFile.value && activeFile.value.matchedInstrumentador) {
    return available.filter(surg => isSurgeryMatch(surg, activeFile.value.matchedInstrumentador));
  }

  return available;
});

// FILTRO Y SEGMENTACIÓN DE ESTADO DEL LOTE
const currentBatchFilter = ref('todos'); // 'todos' | 'listos' | 'parciales' | 'atencion'

const isFileExactReady = (f) => {
  if (f.isConfirmed || f.status !== 'success' || !f.matchedInstrumentador || f.isDuplicate) return false;
  const transferMonto = Number(f.extractedData?.monto_transferido) || 0;

  if (f.matchedInstrumentador?.isOssumOnly && Array.isArray(f.matchedInstrumentador?.ossumLiquidaciones)) {
    const ossumSum = f.matchedInstrumentador.ossumLiquidaciones.reduce(
      (sum, l) => sum + (Number(l.pendingAmount) || 0),
      0
    );
    return ossumSum > 0 && Math.abs(transferMonto - ossumSum) < 1;
  }

  const recMap = reconciliationsMap.value[f.id];
  const cirugiasList = recMap?.cirugias || [];
  if (cirugiasList.length === 0) return false;

  const asignadoMonto = cirugiasList.reduce((sum, c) => sum + (Number(c.parte1) || 0), 0);
  return Math.abs(transferMonto - asignadoMonto) < 0.01;
};

const isFilePartial = (f) => {
  if (f.status !== 'success' || !f.matchedInstrumentador) return false;
  const recMap = reconciliationsMap.value[f.id];
  const cirugiasList = recMap?.cirugias || [];
  if (cirugiasList.length === 0) return false;
  const transferMonto = Number(f.extractedData?.monto_transferido) || 0;
  const asignadoMonto = cirugiasList.reduce((sum, c) => sum + (Number(c.parte1) || 0), 0);
  return Math.abs(transferMonto - asignadoMonto) >= 0.01 || (f.saldoPendienteInterno && f.saldoPendienteInterno > 0);
};

const isFileAttention = (f) => {
  return f.status === 'error' || !f.matchedInstrumentador || f.isDuplicate;
};

const readyFilesCount = computed(() => files.value.filter(isFileExactReady).length);
const partialFilesCount = computed(() => files.value.filter(isFilePartial).length);
const attentionFilesCount = computed(() => files.value.filter(isFileAttention).length);

const filteredBatchFiles = computed(() => {
  if (currentBatchFilter.value === 'listos') {
    return files.value.filter(isFileExactReady);
  }
  if (currentBatchFilter.value === 'parciales') {
    return files.value.filter(isFilePartial);
  }
  if (currentBatchFilter.value === 'atencion') {
    return files.value.filter(isFileAttention);
  }
  return files.value;
});

// COMPROBANTES CON COINCIDENCIA AUTOMÁTICA LISTOS PARA CONCILIAR EN 1 CLIC (Excluye duplicados)
const autoReadyFiles = computed(() => {
  return files.value.filter(isFileExactReady);
});

// RESUMEN DE LOTE COMPLETO
const allFilesConfirmed = computed(() => {
  return files.value.length > 0 && files.value.every(f => f.isConfirmed);
});

const batchTotalMonto = computed(() => {
  return files.value.reduce((sum, f) => sum + (Number(f.extractedData?.monto_transferido) || 0), 0);
});

const batchTotalCirugiasCount = computed(() => {
  let count = 0;
  Object.values(reconciliationsMap.value).forEach(r => {
    if (r.cirugias) count += r.cirugias.length;
  });
  return count;
});

const batchTotalSaldosPendientes = computed(() => {
  return files.value.reduce((sum, f) => sum + (Number(f.saldoPendienteInterno) || 0), 0);
});

const batchTotalImputado = computed(() => {
  let total = 0;
  Object.values(reconciliationsMap.value).forEach(r => {
    if (r.cirugias) {
      total += r.cirugias.reduce((sum, c) => sum + (Number(c.parte1) || 0), 0);
    }
  });
  return total;
});

const batchProgressPercentage = computed(() => {
  const total = batchTotalMonto.value;
  if (!total || total === 0) return 0;
  const imputado = batchTotalImputado.value;
  return Math.min(100, Math.round((imputado / total) * 100));
});

const tokenCache = ref({});

const getOrFetchActivityToken = async (dni) => {
  if (!dni || dni === 'erp-match') return null;
  if (tokenCache.value[dni]) return tokenCache.value[dni];
  try {
    const { data: token, error } = await supabase.rpc('generar_activity_token', { p_instrumentador_dni: String(dni) });
    if (!error && token) {
      tokenCache.value[dni] = token;
      return token;
    }
  } catch (e) {
    console.warn("Error obteniendo activity token:", e);
  }
  return null;
};

const copyInstrumentadorLink = async (inst) => {
  if (!inst || !inst.dni) {
    toast.error("Seleccioná un instrumentador válido.");
    return;
  }
  const token = await getOrFetchActivityToken(inst.dni);
  if (!token) {
    toast.error("No se pudo obtener el enlace del portal para este instrumentador.");
    return;
  }
  const url = `${window.location.origin}/resumen/${token}`;
  try {
    await navigator.clipboard.writeText(url);
    toast.success(`🔗 Enlace del portal de ${inst.nombre} copiado al portapapeles.`);
  } catch (e) {
    toast.error("Error al copiar el enlace.");
  }
};

const copyWhatsAppMessage = async (item) => {
  if (!item || !item.matchedInstrumentador) {
    toast.error("Asigná un instrumentador primero.");
    return;
  }
  const inst = item.matchedInstrumentador;
  const nombrePila = inst.nombre ? inst.nombre.split(' ')[0] : 'colega';
  const token = await getOrFetchActivityToken(inst.dni);
  
  const linkStr = token ? `${window.location.origin}/resumen/${token}` : '';
  
  // Fallback inteligente de monto: si monto_transferido es 0, buscar suma de cirugías conciliadas o libro mayor
  let transferMonto = Number(item.extractedData?.monto_transferido) || 0;
  if (transferMonto <= 0 && reconciliationsMap.value[item.id]?.cirugias?.length > 0) {
    transferMonto = reconciliationsMap.value[item.id].cirugias.reduce((acc, c) => acc + (Number(c.parte1 || c.monto_a_pagar || c.monto) || 0), 0);
  }
  if (transferMonto <= 0 && libroMayorInstrumentadores.value?.length > 0) {
    const lm = libroMayorInstrumentadores.value.find(l => 
      (inst.dni && l.dni && String(l.dni).replace(/\D/g, '') === String(inst.dni).replace(/\D/g, '')) ||
      (l.nombre && inst.nombre && l.nombre.toLowerCase().includes(inst.nombre.toLowerCase()))
    );
    if (lm && Number(lm.total) > 0) {
      transferMonto = Number(lm.total);
    }
  }

  if (transferMonto <= 0) {
    toast.warning("El monto de la transferencia figura en $0,00. Podés hacer doble clic sobre el monto para corregirlo.");
  }

  let msg = `¡Hola ${nombrePila}! Te informo que ya procesamos tu transferencia de ${formatNumber(transferMonto)}.\n`;
  if (linkStr) {
    msg += `Podés ver el detalle de tus cirugías y comprobantes en tu perfil digital:\n${linkStr}\n\n`;
  }
  msg += `¡Muchas gracias por tu trabajo!`;

  try {
    await navigator.clipboard.writeText(msg);
    toast.success(`📲 Mensaje para WhatsApp de ${inst.nombre} copiado al portapapeles.`);
  } catch (e) {
    toast.error("Error al copiar mensaje de WhatsApp.");
  }
};

// HISTORIAL DE CONCILIACIONES Y LIQUIDACIONES DESDE SUPABASE
const fetchConciliacionesHistorial = async () => {
  isHistorialLoading.value = true;
  try {
    const { data, error: rpcErr } = await supabase.rpc('obtener_historial_ordenes_pago');
    if (rpcErr) throw rpcErr;

    const list = data || [];
    // Ordenar de más reciente a más antiguo por fecha de emisión o ID
    list.sort((a, b) => new Date(b.fecha_emision || 0) - new Date(a.fecha_emision || 0) || (b.id - a.id));

    // Mostrar todas las órdenes de pago y liquidaciones del sistema
    historialConciliaciones.value = list;

    // Re-evaluar duplicados en todos los archivos del lote en pantalla
    files.value.forEach(f => {
      checkDuplicateTransfer(f);
    });
  } catch (err) {
    console.warn("Error cargando historial de conciliaciones:", err);
  } finally {
    isHistorialLoading.value = false;
  }
};

const switchToHistorialTab = () => {
  activeMainTab.value = 'historial';
  fetchConciliacionesHistorial();
};

const historialFilterType = ref('conciliaciones'); // 'conciliaciones' | 'todas'
const loadingPdfOrdenId = ref(null);
const expandedGroupKeys = ref({});

const toggleHistorialGroup = (groupKey) => {
  expandedGroupKeys.value[groupKey] = !expandedGroupKeys.value[groupKey];
};

const isConciliacionOrder = (orden) => {
  if (!orden || !orden.notas) return false;
  const norm = orden.notas.toLowerCase().normalize("NFD").replace(/[\u0300-\u036f]/g, "");
  return norm.includes('conciliac') || norm.includes('lote') || norm.includes('transferencia');
};

const filteredHistorialConciliaciones = computed(() => {
  let list = historialConciliaciones.value;

  if (historialFilterType.value === 'conciliaciones') {
    const conciliacionesList = list.filter(isConciliacionOrder);
    if (conciliacionesList.length > 0) {
      list = conciliacionesList;
    }
  }

  if (!historialSearchQuery.value.trim()) {
    return list;
  }
  const q = historialSearchQuery.value.toLowerCase().trim();
  const searchWithoutHash = q.replace(/^#/, '').replace(/^op-?/i, '');

  return list.filter(o => {
    const matchId = String(o.id || '').toLowerCase().includes(searchWithoutHash);
    const matchNombre = o.instrumentadores_nombres?.some(n => String(n).toLowerCase().includes(q)) || String(o.instrumentadores_nombres || '').toLowerCase().includes(q);
    const matchDni = o.instrumentadores_dnis?.some(d => String(d).includes(q)) || String(o.instrumentadores_dnis || '').includes(q);
    const matchNotas = o.notas && o.notas.toLowerCase().includes(q);
    return matchId || matchNombre || matchDni || matchNotas;
  });
});

const groupedHistorialConciliaciones = computed(() => {
  const flatList = filteredHistorialConciliaciones.value;
  if (!flatList || flatList.length === 0) return [];

  const groupsMap = {};

  flatList.forEach((orden) => {
    let dateStr = 'sin-fecha';
    if (orden.fecha_emision) {
      dateStr = String(orden.fecha_emision).slice(0, 10);
    }
    
    // Unificar por lote/fecha de emisión de la conciliación
    const key = `conciliacion_${dateStr}`;

    if (!groupsMap[key]) {
      groupsMap[key] = {
        key: key,
        fecha: orden.fecha_emision,
        ordenes: [],
        totalMonto: 0,
        profesionalesSet: new Set()
      };
    }

    groupsMap[key].ordenes.push(orden);
    const monto = parseFloat(orden.monto_total_general || orden.monto_total || orden.monto || 0);
    if (!isNaN(monto) && monto > 0) {
      groupsMap[key].totalMonto += monto;
    }

    if (orden.notas && orden.notas.includes('Período ERP:')) {
      const match = orden.notas.match(/Período ERP:\s*([^|\]]+)/i);
      if (match && match[1]) {
        groupsMap[key].detectedPeriodoErp = match[1].trim();
      }
    }

    if (Array.isArray(orden.instrumentadores_nombres)) {
      orden.instrumentadores_nombres.forEach(n => {
        if (n) groupsMap[key].profesionalesSet.add(n);
      });
    } else if (orden.instrumentadores_nombres) {
      groupsMap[key].profesionalesSet.add(orden.instrumentadores_nombres);
    }
  });

  const sortedGroups = Object.values(groupsMap).sort((a, b) => new Date(b.fecha || 0) - new Date(a.fecha || 0));

  const totalGroups = sortedGroups.length;

  sortedGroups.forEach((g, idx) => {
    g.loteNumber = totalGroups - idx;
    g.isConciliacion = true;
    
    let dateStr = g.fecha ? String(g.fecha).slice(0, 10) : '';
    const meta = libroMayorMetaMap[dateStr] || {};

    g.periodoLibroMayor = meta.periodo || g.detectedPeriodoErp || null;
    g.montoErp = meta.montoErp !== undefined ? meta.montoErp : g.totalMonto;
    g.montoInstrumentadores = meta.montoInstrumentadores !== undefined ? meta.montoInstrumentadores : g.montoErp;
    g.motivoDiferencia = meta.motivo || 'Conciliación estándar procesada';
    g.diferenciaMonto = g.totalMonto - g.montoInstrumentadores;
    g.estadoConciliacion = meta.estado || (Math.abs(g.diferenciaMonto) < 0.01 ? 'cuadrado' : 'diferencia');

    g.title = `Conciliación #${g.loteNumber}`;
    g.headerDisplayTitle = g.periodoLibroMayor 
      ? `Conciliación #${g.loteNumber} · Libro Mayor ${g.periodoLibroMayor}`
      : `Conciliación #${g.loteNumber}`;

    const profs = Array.from(g.profesionalesSet);
    g.profesionalesResumen = profs.length > 0 
      ? (profs.slice(0, 3).join(', ') + (profs.length > 3 ? ` +${profs.length - 3} más` : ''))
      : 'Profesional no especificado';
  });

  return sortedGroups;
});

const formatInstrumentadorNames = (val) => {
  if (Array.isArray(val)) return val.join(', ') || 'Profesional no especificado';
  return val || 'Profesional no especificado';
};

const formatInstrumentadorDnis = (val) => {
  if (Array.isArray(val)) return val.join(', ') || 'N/A';
  return val || 'N/A';
};

const downloadIndividualOrderPdf = async (orden) => {
  if (!orden || !orden.id) return;
  try {
    loadingPdfOrdenId.value = orden.id;
    const ordenIdNum = Number(orden.id);
    const { data: detalle, error: rpcErr } = await supabase.rpc('obtener_detalle_orden_pago', {
      p_orden_id: ordenIdNum
    });
    if (rpcErr) throw rpcErr;
    if (!detalle) throw new Error('No se encontraron detalles para la orden.');
    generatePDF(detalle);
    toast.success(`Reporte PDF de Orden #${orden.id} descargado.`);
  } catch (err) {
    console.error("Error al generar PDF individual:", err);
    toast.error("No se pudo generar el PDF de la orden.");
  } finally {
    loadingPdfOrdenId.value = null;
  }
};

// CONCILIACIÓN AUTOMÁTICA EN LOTE
const confirmarLoteAutomatico = async () => {
  const readyList = autoReadyFiles.value;
  if (readyList.length === 0) return;

  isSubmitting.value = true;
  let successCount = 0;
  const notificationsQueue = [];

  try {
    for (const fileItem of readyList) {
      fileItem.isSubmitting = true;
      fileItem.submittingError = null;

      const transferMonto = Number(fileItem.extractedData?.monto_transferido) || 0;
      const fileCirugias = reconciliationsMap.value[fileItem.id]?.cirugias || [];
      const cirugiasTotal = fileCirugias.reduce((sum, c) => sum + (Number(c.parte1) || 0), 0);
      const montoFinalGeneral = cirugiasTotal > 0 ? cirugiasTotal : transferMonto;
      const isOssumOnly = Boolean(fileItem.matchedInstrumentador?.isOssumOnly || String(fileItem.matchedInstrumentador?.dni || '').startsWith('ossum:'));

      // Subida automática y segura del comprobante bancario a R2
      let objectKey = fileItem.uploadedObjectKey || null;
      if (!objectKey) {
        try {
          objectKey = await uploadComprobanteToR2(fileItem);
        } catch (uploadErr) {
          fileItem.isSubmitting = false;
          fileItem.submittingError = uploadErr.message;
          console.error(`Error al subir comprobante para ${fileItem.name}:`, uploadErr);
          toast.error(`No se pudo subir el comprobante de ${fileItem.name}: ${uploadErr.message}`);
          continue; // No registrar la orden si no se pudo subir el comprobante
        }
      }

      let batchOrdenId = null;
      let rpcErr = null;
      const giqCirugias = fileCirugias.filter(c => !c.isOssumOnly && !String(c.id).startsWith('ossum-'));
      if (!isOssumOnly && giqCirugias.length > 0) {
        const ordenDePago = {
          monto_total_general: montoFinalGeneral,
          comprobante_object_key: objectKey,
          notas: `[CONCILIACIÓN DE PAGOS EN LOTE] ${fileItem.extractedData?.destinatario_nombre || ''} - Ref: ${fileItem.extractedData?.numero_operacion || 'Comprobante Conciliado'}`,
          pagos: [
            {
              instrumentador_dni: fileItem.matchedInstrumentador.dni,
              monto_total_instrumentador: montoFinalGeneral,
              cirugias: giqCirugias.map(c => ({
                id: c.id,
                monto: Number(c.parte1) || 0
              }))
            }
          ]
        };

        const resRpc = await supabase.rpc('registrar_orden_de_pago', { p_orden: ordenDePago });
        batchOrdenId = resRpc.data;
        rpcErr = resRpc.error;
      }

      fileItem.isSubmitting = false;

      if (!rpcErr) {
        fileItem.isConfirmed = true;
        fileItem.saldoPendienteInterno = 0;
        fileItem.uploadedObjectKey = objectKey;
        successCount++;

        // Notificar estado sanitizado "cobrada" hacia OSSUM COR si corresponde a liquidaciones OSSUM
        notifyOssumLiquidationsPaid({
          fileItem,
          objectKey,
          totalPaid: montoFinalGeneral,
        }).catch(() => {});

        // Recopilar para despacho en lote optimizado (Resend Email + Web Push) solo si tiene DNI real GIQ
        if (objectKey && !isOssumOnly && fileItem.matchedInstrumentador?.dni) {
          const nombresPacientes = Array.isArray(fileCirugias)
            ? fileCirugias.map(c => {
                const pName = c.paciente_nombre || c.paciente || '';
                const instName = c.institucion || c.sanatorio ? `(${c.institucion || c.sanatorio})` : '';
                return [pName, instName].filter(Boolean).join(' ') || 'Cirugía realizada';
              })
            : [];

          notificationsQueue.push({
            instrumentadorDni: fileItem.matchedInstrumentador.dni,
            instrumentadorNombre: fileItem.matchedInstrumentador.nombre_completo || fileItem.extractedData?.destinatario_nombre,
            instrumentadorEmail: fileItem.matchedInstrumentador.email,
            montoTotal: montoFinalGeneral,
            fechaEmision: fileItem.extractedData?.fecha || new Date().toISOString().split('T')[0],
            cirugiasCount: fileCirugias?.length || 0,
            pacientes: nombresPacientes,
            ordenId: batchOrdenId,
            comprobanteObjectKey: objectKey
          });
        }
      } else {
        fileItem.submittingError = rpcErr.message;
        console.error(`Error RPC al registrar orden para ${fileItem.name}:`, rpcErr);
      }
    }

    // Despacho optimizado en batch de todas las notificaciones
    if (notificationsQueue.length > 0) {
      notificarLoteComprobantes(notificationsQueue)
        .then(summary => {
          if (summary.emailsSent > 0) {
            toast.info(`📧 ${summary.emailsSent} correo(s) de liquidación enviados a instrumentadores.`);
          }
          if (summary.sinEmail > 0) {
            console.warn(`[Conciliador] ${summary.sinEmail} instrumentadores no tienen email configurado.`);
          }
        })
        .catch(err => console.warn('[Conciliador] Error en notificaciones de lote:', err));
    }

    toast.success(`⚡ ¡Lote procesado! Se conciliaron ${successCount} comprobantes con sus comprobantes adjuntos.`);
    saveDraftDebounced();
    fetchInitialData();
  } catch (err) {
    console.error("Error en conciliación de lote:", err);
    toast.error("Error al procesar el lote automático.");
  } finally {
    isSubmitting.value = false;
  }
};

// VINCULACIÓN CON ENTER EN BUSCADOR DE CIRUGÍAS
const handleSurgerySearchEnter = () => {
  const available = filteredAvailableSurgeries.value;
  if (available.length > 0) {
    addSurgeryToActiveDirect(available[0]);
  }
};

// MANEJADOR DE TECLADO GLOBAL (ESC / ENTER / ZOOM)
const handleGlobalKeyDown = (e) => {
  if (e.key === 'Escape') {
    if (showComprobanteViewerModal.value) {
      closeComprobanteModal();
    } else if (showObservacionesModal.value) {
      showObservacionesModal.value = false;
    } else if (showInstSearchModal.value) {
      showInstSearchModal.value = false;
    } else if (showImputacionModal.value) {
      showImputacionModal.value = false;
    }
  } else if (showComprobanteViewerModal.value) {
    if (e.key === '+' || e.key === '=') {
      zoomIn();
    } else if (e.key === '-') {
      zoomOut();
    } else if (e.key === '0') {
      resetZoom();
    }
  }
};

// EXPORTAR RESUMEN PDF DE LOTE CONCILIADO
const downloadBatchSummaryPdf = () => {
  try {
    const doc = new jsPDF();
    const now = new Date().toLocaleString('es-AR');

    doc.setFontSize(16);
    doc.text("GESTIÓN IQ - Resumen de Conciliación de Pagos", 14, 20);
    doc.setFontSize(10);
    doc.text(`Fecha de Cierre: ${now}`, 14, 27);
    doc.text(`Total Comprobantes: ${files.value.length} | Cirugías Saldadas: ${batchTotalCirugiasCount.value}`, 14, 33);
    doc.text(`Monto Total Procesado: $${formatNumber(batchTotalMonto.value)}`, 14, 39);

    const tableRows = [];
    files.value.forEach(f => {
      const recMap = reconciliationsMap.value[f.id]?.cirugias || [];
      const cxStr = recMap.map(c => `${c.paciente} ($${formatNumber(c.parte1)})`).join(', ');

      tableRows.push([
        f.name,
        f.extractedData?.destinatario_nombre || 'N/A',
        f.matchedInstrumentador?.nombre || 'N/A',
        `$${formatNumber(f.extractedData?.monto_transferido || 0)}`,
        cxStr || 'Sin cirugías',
        f.saldoPendienteInterno > 0 ? `S.Pend: $${formatNumber(f.saldoPendienteInterno)}` : 'Saldado $0'
      ]);
    });

    doc.autoTable({
      startY: 46,
      head: [['Archivo', 'Destinatario', 'Instrumentador', 'Monto Transferido', 'Cirugías Imputadas', 'Estado Saldo']],
      body: tableRows,
      styles: { fontSize: 8 },
      headStyles: { fillColor: [79, 70, 229] }
    });

    doc.save(`Conciliacion_Lote_${new Date().toISOString().slice(0, 10)}.pdf`);
    toast.success("Resumen de Conciliación PDF generado correctamente.");
  } catch (err) {
    console.error("Error generando PDF de resumen:", err);
    toast.error("Error al generar el PDF de resumen.");
  }
};

const sanitizeMatchedInstrumentador = (inst) => {
  if (!inst) return null;
  let dni = inst.dni;
  if (!dni || dni === 'erp-match' || String(dni).trim() === '') {
    dni = null;
  }

  if (dni) {
    dni = String(dni).replace(/\D/g, '');
  }

  if (!dni && inst.nombre && instrumentadoresOptions.value.length > 0) {
    const normName = inst.nombre.toLowerCase().normalize("NFD").replace(/[\u0300-\u036f]/g, "").trim();
    const found = instrumentadoresOptions.value.find(i => {
      const optName = (i.nombre || '').toLowerCase().normalize("NFD").replace(/[\u0300-\u036f]/g, "").trim();
      return optName === normName || (optName.length > 3 && (optName.includes(normName) || normName.includes(optName)));
    });
    if (found && found.dni) {
      dni = String(found.dni).replace(/\D/g, '');
    }
  }

  if (!dni) return null;

  return {
    dni: dni,
    nombre: inst.nombre || 'Instrumentador'
  };
};

// ABRIR MODAL PRINCIPAL DE IMPUTACIÓN DE CIRUGÍAS
const openImputacionModal = (item) => {
  const sanitized = sanitizeMatchedInstrumentador(item?.matchedInstrumentador);
  if (!sanitized || !sanitized.dni) {
    toast.error(`⚠️ El comprobante "${item.name}" no tiene un instrumentador vinculado con DNI registrado. Hacé clic en "🔍 Asignar..." para seleccionar el instrumentador.`);
    openInstrumentadorSearchModal(item);
    return;
  }
  item.matchedInstrumentador = sanitized;
  setActiveFile(item);
  surgerySearchQuery.value = '';
  targetPreallocatedAmount.value = 0;
  showAllSurgeriesOverride.value = false;
  showImputacionModal.value = true;
};

// ABRIR MODAL BUSCADOR DE INSTRUMENTADORES
const openInstrumentadorSearchModal = (item) => {
  targetInstFile.value = item;
  instSearchQuery.value = '';
  showInstSearchModal.value = true;
  nextTick(() => {
    instSearchInputRef.value?.focus();
  });
};

const filteredInstrumentadoresOptions = computed(() => {
  if (!instSearchQuery.value.trim()) {
    return instrumentadoresOptions.value;
  }
  const q = instSearchQuery.value.toLowerCase().trim();
  return instrumentadoresOptions.value.filter(i => 
    i.nombre.toLowerCase().includes(q) || String(i.dni).includes(q)
  );
});

const asociacionesBancariasList = ref([]);

const selectInstrumentadorFromModal = async (inst) => {
  const fileItem = targetInstFile.value;
  if (!fileItem) return;

  const cleanInstDni = String(inst.dni || '').replace(/\D/g, '');
  const normInstName = String(inst.nombre || '').toLowerCase().normalize("NFD").replace(/[\u0300-\u036f]/g, "").trim();
  const erpMatch = Array.isArray(libroMayorSummary.value)
    ? libroMayorSummary.value.find(lm => {
        const cuitDigits = String(lm.cuitCuil || '').replace(/\D/g, '');
        const lmName = String(lm.instrumentadorNombre || '').toLowerCase().normalize("NFD").replace(/[\u0300-\u036f]/g, "").trim();
        return (cleanInstDni && cuitDigits.includes(cleanInstDni)) ||
          (normInstName && lmName && (lmName === normInstName || (normInstName.length > 3 && (lmName.includes(normInstName) || normInstName.includes(lmName)))));
      })
    : null;

  fileItem.matchedInstrumentador = {
    dni: inst.dni,
    nombre: inst.nombre,
    ...(erpMatch?.ossumLiquidaciones ? { ossumLiquidaciones: erpMatch.ossumLiquidaciones } : {}),
  };

  // Re-evaluar duplicados por seguridad
  checkDuplicateTransfer(fileItem);

  // Auto vincular cirugías pendientes para este profesional si coinciden
  autoMatchSurgeriesForFile(fileItem);

  // Iniciar subida del comprobante a R2 en segundo plano
  uploadComprobanteToR2(fileItem).catch(err => {
    console.warn("Subida en segundo plano pendiente:", err);
  });

  if (rememberAccountRule.value && fileItem.extractedData) {
    try {
      const cleanCuit = fileItem.extractedData.destinatario_cuit_cuil ? fileItem.extractedData.destinatario_cuit_cuil.replace(/\D/g, '') : null;
      const cleanAlias = fileItem.extractedData.destinatario_cbu_alias ? fileItem.extractedData.destinatario_cbu_alias.trim().toLowerCase() : null;

      if (cleanCuit || cleanAlias) {
        const newAsoc = {
          cuit_cuil: cleanCuit,
          cbu_alias: cleanAlias,
          titular_nombre: fileItem.extractedData.destinatario_nombre,
          banco: fileItem.extractedData.destinatario_banco,
          instrumentador_dni: inst.dni,
          instrumentador_nombre: inst.nombre
        };

        const existingIdx = asociacionesBancariasList.value.findIndex(a => 
          (cleanCuit && a.cuit_cuil === cleanCuit) || (cleanAlias && a.cbu_alias === cleanAlias)
        );

        if (existingIdx >= 0) {
          asociacionesBancariasList.value[existingIdx] = newAsoc;
        } else {
          asociacionesBancariasList.value.push(newAsoc);
        }

        let existingRow = null;
        if (cleanCuit) {
          const { data } = await supabase
            .from('conciliacion_asociaciones_bancarias')
            .select('id')
            .eq('cuit_cuil', cleanCuit)
            .limit(1)
            .maybeSingle();
          existingRow = data;
        } else if (cleanAlias) {
          const { data } = await supabase
            .from('conciliacion_asociaciones_bancarias')
            .select('id')
            .eq('cbu_alias', cleanAlias)
            .limit(1)
            .maybeSingle();
          existingRow = data;
        }

        if (existingRow?.id) {
          await supabase
            .from('conciliacion_asociaciones_bancarias')
            .update(newAsoc)
            .eq('id', existingRow.id);
        } else {
          await supabase
            .from('conciliacion_asociaciones_bancarias')
            .insert(newAsoc);
        }
        toast.success(`Asociación de titular aprendida para ${inst.nombre}.`);
      }
    } catch (e) {
      console.warn("Error guardando asociación bancaria:", e);
    }
  }

  setActiveFile(fileItem);
  showInstSearchModal.value = false;
  targetInstFile.value = null;
  saveDraftDebounced();
};

// EMPAREJAMIENTO CON REGLAS APRENDIDAS (TITULARES CRUZADOS)
const tryMatchWithAsociacionesBancarias = (item) => {
  if (item.matchedInstrumentador || !item.extractedData) return;
  const cuit = item.extractedData.destinatario_cuit_cuil ? item.extractedData.destinatario_cuit_cuil.replace(/\D/g, '') : '';
  const alias = item.extractedData.destinatario_cbu_alias ? item.extractedData.destinatario_cbu_alias.trim().toLowerCase() : '';

  if (!cuit && !alias) return;

  const found = asociacionesBancariasList.value.find(a => 
    (cuit && a.cuit_cuil && a.cuit_cuil === cuit) ||
    (alias && a.cbu_alias && a.cbu_alias.toLowerCase() === alias)
  );

  if (found && found.instrumentador_dni) {
    item.matchedInstrumentador = {
      dni: String(found.instrumentador_dni).replace(/\D/g, ''),
      nombre: found.instrumentador_nombre || 'Instrumentador'
    };
    item.matchType = 'regla_aprendida';
    item.titularAprendido = found.titular_nombre || item.extractedData.destinatario_nombre;
  }
};

// VARIABLES Y MÉTODOS PARA EDICIÓN INLINE DE MONTO Y ELIMINACIÓN
const editingMontoFileId = ref(null);
const tempEditingMonto = ref(0);

const startInlineMonto = (item) => {
  editingMontoFileId.value = item.id;
  tempEditingMonto.value = Number(item.extractedData?.monto_transferido) || 0;
};

const saveInlineMonto = (item) => {
  if (!item.extractedData) {
    item.extractedData = {};
  }
  item.extractedData.monto_transferido = Math.max(0, Number(tempEditingMonto.value) || 0);
  editingMontoFileId.value = null;
  if (item.matchedInstrumentador) {
    autoMatchSurgeriesForFile(item);
  }
  reEvaluateAllDuplicates();
  saveDraftDebounced();
  toast.success(`Monto actualizado para ${item.name}: ${formatNumber(item.extractedData.monto_transferido)}`);
};

const cancelInlineMonto = () => {
  editingMontoFileId.value = null;
};

const removeFileItem = (itemToRemove) => {
  if (!itemToRemove) return;
  const idx = files.value.findIndex(f => f.id === itemToRemove.id);
  if (idx !== -1) {
    const name = files.value[idx].name;
    if (reconciliationsMap.value[itemToRemove.id]) {
      delete reconciliationsMap.value[itemToRemove.id];
    }
    files.value.splice(idx, 1);
    if (activeFileId.value === itemToRemove.id) {
      activeFileId.value = files.value[0]?.id || null;
    }
    reEvaluateAllDuplicates();
    saveDraftDebounced();
    toast.info(`Comprobante ${name} quitado del lote.`);
  }
};

const reEvaluateAllDuplicates = () => {
  files.value.forEach(f => {
    checkDuplicateTransfer(f);
  });
};

// NORMALIZACIÓN Y VALIDACIÓN ESTRICTA DE CÓDIGOS DE OPERACIÓN BANCARIA (ANTI FALSOS POSITIVOS)
const isValidOpCode = (code) => {
  if (!code) return false;
  const str = String(code).trim();
  
  // Descartar si es formato de fecha (DD/MM/YYYY, YYYY-MM-DD, DDMMAAAA, AAAAMMDD, etc.)
  if (/^\d{1,2}[\/\.-]\d{1,2}[\/\.-]\d{2,4}$/.test(str)) return false;
  if (/^(?:19|20)\d{6}$/.test(str)) return false; // YYYYMMDD
  if (/^\d{2}(?:0[1-9]|1[0-2])(?:19|20)\d{2}$/.test(str)) return false; // DDMMAAAA
  if (/^\d{2}(?:0[1-9]|1[0-2])\d{2}$/.test(str)) return false; // DDMMAA

  const cleaned = str.toLowerCase()
    .replace(/^(?:op|operacion|operación|nro|n°|num|numero|número|comp|comprobante|trans|transferencia|coelsa|referencia|ref)[:\.\-\s]*/i, '')
    .replace(/[\s\-_]/g, '');

  const genericTerms = ['na', 'null', 'undefined', 'noespecificado', 'sinnro', 'sinnumero', 'comprobante', 'transferencia', 'pendiente', 'error', 'robante', 'ferencia', 'exitoso', 'aprobado', 'inmediata'];
  if (genericTerms.includes(cleaned)) return false;

  if (cleaned.length < 5 || !/\d/.test(cleaned)) return false;
  if (/^(.)\1+$/.test(cleaned)) return false;

  return true;
};

const normalizeOpCode = (code) => {
  if (!isValidOpCode(code)) return '';
  return String(code).toLowerCase()
    .replace(/^(?:op|operacion|operación|nro|n°|num|numero|número|comp|comprobante|trans|transferencia|coelsa|referencia|ref)[:\.\-\s]*/i, '')
    .replace(/[\s\-_]/g, '');
};

// VERIFICAR DUPLICADOS EN HISTORIAL DE ÓRDENES Y LOTE ACTIVO (CREÍBLE, SIN FALSOS POSITIVOS)
const checkDuplicateTransfer = (fileItem) => {
  if (!fileItem) return;
  if (fileItem.overrideDuplicate) {
    fileItem.isDuplicate = false;
    return;
  }
  fileItem.isDuplicate = false;
  fileItem.duplicateOrderInfo = null;

  const rawOp = fileItem.extractedData?.numero_operacion ? String(fileItem.extractedData.numero_operacion).trim() : '';
  const normOp = normalizeOpCode(rawOp);
  const fileHash = fileItem.fileHash || '';
  const myCuit = fileItem.extractedData?.destinatario_cuit_cuil ? String(fileItem.extractedData.destinatario_cuit_cuil).replace(/\D/g, '') : '';
  const myDni = fileItem.matchedInstrumentador?.dni ? String(fileItem.matchedInstrumentador.dni).replace(/\D/g, '') : '';
  const myMonto = Math.round(Number(fileItem.extractedData?.monto_transferido) || 0);

  // 1. Chequeo contra el historial de órdenes de pago registradas en Supabase
  if (historialConciliaciones.value && historialConciliaciones.value.length > 0) {
    const found = historialConciliaciones.value.find(orden => {
      // A. Coincidencia por comprobante_object_key exacto
      if (fileItem.uploadedObjectKey && orden.comprobante_object_key && orden.comprobante_object_key === fileItem.uploadedObjectKey) {
        return true;
      }

      // B. Coincidencia estricta de número de operación bancaria (requiere además coincidencia de DNI, CUIT o Monto)
      if (normOp && normOp.length >= 5) {
        const ordenOp = normalizeOpCode(orden.numero_comprobante || orden.numero_operacion || '');
        if (ordenOp && ordenOp === normOp) {
          const ordenDni = orden.instrumentador_dni ? String(orden.instrumentador_dni).replace(/\D/g, '') : '';
          const ordenMonto = Math.round(Number(orden.total_liquidado || orden.monto_total || orden.monto) || 0);
          
          if ((myDni && ordenDni && myDni === ordenDni) || (myMonto > 0 && ordenMonto > 0 && myMonto === ordenMonto)) {
            return true;
          }
        }
      }

      return false;
    });

    if (found) {
      fileItem.isDuplicate = true;
      fileItem.duplicateOrderInfo = {
        id: found.id,
        fecha: found.fecha_emision,
        tipo: 'historico'
      };
      return;
    }
  }

  // 2. Chequeo contra duplicados dentro del mismo lote activo
  const siblingDuplicate = files.value.find(other => {
    if (other.id === fileItem.id) return false;
    
    // A. Mismo archivo físico exacto subido dos veces (mismo SHA-256 no vacío)
    if (fileHash && other.fileHash && fileHash.length >= 16 && fileHash === other.fileHash) {
      return true;
    }

    // B. Mismo número de comprobante bancario válido (requiere además coincidencia en CUIT, DNI o Monto)
    const otherRawOp = other.extractedData?.numero_operacion ? String(other.extractedData.numero_operacion).trim() : '';
    const otherNormOp = normalizeOpCode(otherRawOp);
    
    if (normOp && otherNormOp && normOp.length >= 5 && normOp === otherNormOp) {
      const otherCuit = other.extractedData?.destinatario_cuit_cuil ? String(other.extractedData.destinatario_cuit_cuil).replace(/\D/g, '') : '';
      const otherDni = other.matchedInstrumentador?.dni ? String(other.matchedInstrumentador.dni).replace(/\D/g, '') : '';
      const otherMonto = Math.round(Number(other.extractedData?.monto_transferido) || 0);

      const matchIdentity = (myCuit && otherCuit && myCuit === otherCuit) || (myDni && otherDni && myDni === otherDni);
      const matchAmount = myMonto > 0 && otherMonto > 0 && myMonto === otherMonto;

      if (matchIdentity || matchAmount) {
        return true;
      }
    }

    return false;
  });

  if (siblingDuplicate) {
    fileItem.isDuplicate = true;
    fileItem.duplicateOrderInfo = {
      id: 'Lote actual',
      fecha: new Date().toISOString(),
      tipo: 'mismo_lote',
      nombreArchivo: siblingDuplicate.name
    };
    return;
  }
};

const allowDuplicateProcessing = (fileItem) => {
  if (!fileItem) return;
  fileItem.isDuplicate = false;
  fileItem.overrideDuplicate = true;
  toast.info(`Alerta de duplicado omitida para ${fileItem.name}.`);
  saveDraftDebounced();
};

const allowAllDuplicatesProcessing = () => {
  files.value.forEach(f => {
    if (f.isDuplicate) {
      f.isDuplicate = false;
      f.overrideDuplicate = true;
    }
  });
  toast.info("Se han omitido las alertas de duplicados para todos los comprobantes.");
  saveDraftDebounced();
};

// CONVERTIR BASE64 A BLOB
const base64ToBlob = (base64, mimeType = 'application/pdf') => {
  const byteCharacters = atob(base64);
  const byteNumbers = new Array(byteCharacters.length);
  for (let i = 0; i < byteCharacters.length; i++) {
    byteNumbers[i] = byteCharacters.charCodeAt(i);
  }
  const byteArray = new Uint8Array(byteNumbers);
  return new Blob([byteArray], { type: mimeType });
};

// SUBIDA DIRECTA DE COMPROBANTE A CLOUDFLARE R2
const uploadComprobanteToR2 = async (fileItem) => {
  if (!fileItem) return null;
  if (fileItem.uploadedObjectKey) return fileItem.uploadedObjectKey;

  let fileBlob = fileItem.rawFile;
  const fileName = fileItem.name || 'comprobante.pdf';
  let ext = fileName.split('.').pop() || 'pdf';
  ext = ext.toLowerCase();

  let contentType = fileItem.type;
  if (!contentType) {
    if (ext === 'pdf') contentType = 'application/pdf';
    else if (ext === 'png') contentType = 'image/png';
    else if (ext === 'webp') contentType = 'image/webp';
    else contentType = 'image/jpeg';
  }

  if (!fileBlob && fileItem.fileBase64) {
    fileBlob = base64ToBlob(fileItem.fileBase64, contentType);
  }

  if (!fileBlob) {
    console.warn(`No hay archivo ni base64 disponible para subir de ${fileName}`);
    return null;
  }

  const baseName = crypto.randomUUID();

  // 1. Obtener URL pre-firmada desde Supabase Edge Function
  const { data: presignedData, error: presignedErr } = await supabase.functions.invoke('b2-presigned-url', {
    body: {
      area: 'comprobantes-pago',
      owner: 'conciliacion',
      contentType: contentType,
      extension: ext,
      isThumb: false,
      baseName: baseName
    }
  });

  if (presignedErr || !presignedData?.uploadUrl) {
    throw new Error(presignedErr?.message || 'Error al obtener URL pre-firmada de almacenamiento R2.');
  }

  // 2. Transferir buffer de archivo a Cloudflare R2 vía HTTP PUT
  const uploadResponse = await fetch(presignedData.uploadUrl, {
    method: 'PUT',
    headers: {
      'Content-Type': contentType
    },
    body: fileBlob
  });

  if (!uploadResponse.ok) {
    throw new Error(`Fallo en la subida a almacenamiento R2 (${uploadResponse.status} ${uploadResponse.statusText})`);
  }

  fileItem.uploadedObjectKey = presignedData.objectKey;
  saveDraftDebounced();
  return presignedData.objectKey;
};

// AUTO-VINCULACIÓN INTELIGENTE DE CIRUGÍAS PENDIENTES (OSSUM LOTE + SUBSET SUM)
const findExactOssumLiqSubset = (liqs, targetAmount) => {
  if (!Array.isArray(liqs) || liqs.length === 0 || targetAmount <= 0) return null;
  const exactSingle = liqs.find(l => Math.abs(Number(l.pendingAmount ?? l.totalAmount ?? 0) - targetAmount) < 1);
  if (exactSingle) return [exactSingle];

  if (liqs.length > 1 && liqs.length <= 12) {
    const n = liqs.length;
    for (let mask = 1; mask < (1 << n); mask++) {
      let sum = 0;
      const subset = [];
      for (let i = 0; i < n; i++) {
        if (mask & (1 << i)) {
          sum += Number(liqs[i].pendingAmount ?? liqs[i].totalAmount ?? 0);
          subset.push(liqs[i]);
        }
      }
      if (Math.abs(sum - targetAmount) < 1) return subset;
    }
  }
  return null;
};

const autoMatchSurgeriesForFile = (fileItem) => {
  if (!fileItem || !fileItem.matchedInstrumentador || !fileItem.id) return;
  if (!reconciliationsMap.value[fileItem.id]) {
    reconciliationsMap.value[fileItem.id] = { cirugias: [] };
  }

  // Si ya tiene cirugías vinculadas, conservar selección actual
  if (reconciliationsMap.value[fileItem.id].cirugias.length > 0) return;

  const transferMonto = Number(fileItem.extractedData?.monto_transferido) || 0;

  // 0. Si el profesional viene vinculado con liquidaciones de OSSUM COR, precargar sus cirugías/pacientes
  const ossumLiqs = fileItem.matchedInstrumentador.ossumLiquidaciones;
  if (Array.isArray(ossumLiqs) && ossumLiqs.length > 0) {
    const matchedLiqs = transferMonto > 0
      ? (findExactOssumLiqSubset(ossumLiqs, transferMonto) || (ossumLiqs.length === 1 ? ossumLiqs : null))
      : ossumLiqs;

    const sourceLiqs = matchedLiqs || ossumLiqs;
    let ossumFees = sourceLiqs.flatMap(l =>
      (Array.isArray(l.fees) ? l.fees : []).map(f => ({ ...f, _liqNumero: l.numero }))
    );

    // Si hay múltiples liquidaciones y ninguna coincidió exacto por total de LIQ, evitar volcar todas y pasarse del monto
    if (!matchedLiqs && transferMonto > 0 && ossumFees.length > 0) {
      let acc = 0;
      const capped = [];
      for (const f of ossumFees) {
        const amt = Number(f.totalAmount ?? f.amount ?? 0);
        if (amt <= 0) continue;
        if (acc + amt <= transferMonto + 1) {
          capped.push(f);
          acc += amt;
        }
      }
      if (capped.length > 0) ossumFees = capped;
    }

    if (ossumFees.length > 0) {
      const seenKeys = new Set();
      let totalImputado = 0;

      const normText = (v) =>
        String(v || '')
          .normalize('NFD')
          .replace(/[\u0300-\u036f]/g, '')
          .toLowerCase()
          .replace(/[^a-z0-9\s]/g, ' ')
          .replace(/\s+/g, ' ')
          .trim();

      for (const fee of ossumFees) {
        let giqMatch = allPendingSurgeries.value.find(s =>
          !s.esPagada && (
            (fee.giqReporteId && Number(s.id) === Number(fee.giqReporteId)) ||
            (fee.giqIdCirugia && String(s.id_cirugia || '').toUpperCase() === String(fee.giqIdCirugia).toUpperCase())
          )
        );

        // Fallback por instrumentador + paciente normalizado (+ fecha cercana) si OSSUM no trajo giqReporteId
        if (!giqMatch && fee.patientName) {
          const feePat = normText(fee.patientName);
          const feeDate = fee.surgeryDate ? String(fee.surgeryDate).slice(0, 10) : '';
          const instCandidates = allPendingSurgeries.value.filter(s =>
            !s.esPagada &&
            !seenKeys.has(s.id) &&
            isSurgeryMatch(s, fileItem.matchedInstrumentador)
          );
          const patMatches = instCandidates.filter(s => {
            const sPat = normText(s.paciente);
            return sPat && feePat && (sPat === feePat || (sPat.length >= 5 && feePat.length >= 5 && (sPat.includes(feePat) || feePat.includes(sPat))));
          });
          if (patMatches.length === 1) {
            giqMatch = patMatches[0];
          } else if (patMatches.length > 1) {
            giqMatch = patMatches.find(s => feeDate && String(s.fecha_cirugia || '').slice(0, 10) === feeDate) || patMatches[0];
          }
        }

        const itemId = giqMatch ? giqMatch.id : `ossum-${fee.surgeryId || fee.surgeryVisibleNumber || fee._liqNumero}`;
        if (seenKeys.has(itemId)) continue;
        seenKeys.add(itemId);

        const feeMonto = Number(fee.totalAmount ?? fee.amount ?? 0);
        const cxMonto = giqMatch ? (Number(giqMatch.monto_a_pagar || giqMatch.monto) || feeMonto) : feeMonto;
        const imputed = feeMonto > 0 ? feeMonto : cxMonto;
        totalImputado += imputed;

        reconciliationsMap.value[fileItem.id].cirugias.push({
          id: itemId,
          paciente: giqMatch?.paciente || fee.patientName || 'Paciente OSSUM',
          medico: giqMatch ? `${giqMatch.medico || 'Ficha GIQ'} · ${fee._liqNumero}` : `${fee._liqNumero || 'OSSUM'} (Sin ficha GIQ)`,
          lugar_cirugia: giqMatch?.lugar_cirugia || fee.institutionName || 'N/A',
          fecha_cirugia: giqMatch?.fecha_cirugia || (fee.surgeryDate ? String(fee.surgeryDate).slice(0, 10) : ''),
          totalCx: cxMonto,
          esDividido: false,
          parte1: imputed,
          parte2: 0,
          isOssumOnly: !giqMatch,
          ossumLiqNumero: fee._liqNumero || null
        });
      }

      if (reconciliationsMap.value[fileItem.id].cirugias.length > 0) {
        fileItem.isAiCombined = reconciliationsMap.value[fileItem.id].cirugias.length > 1;
        fileItem.aiCombinedCount = reconciliationsMap.value[fileItem.id].cirugias.length;
        fileItem.saldoPendienteInterno = Math.max(0, transferMonto - totalImputado);
        saveDraftDebounced();
        return;
      }
    }
  }

  if (transferMonto <= 0) return;

  const instSurgeries = allPendingSurgeries.value.filter(s => 
    !s.esPagada && isSurgeryMatch(s, fileItem.matchedInstrumentador)
  );

  if (instSurgeries.length === 0) return;

  const conceptoRef = fileItem.extractedData?.concepto || '';
  const transferDate = fileItem.extractedData?.fecha_transferencia || null;

  // 1. Algoritmo Subset Sum de Programación Dinámica: Encontrar combinación exacta de cirugías
  const exactSubset = findExactSurgerySubset(instSurgeries, transferMonto, conceptoRef, transferDate);
  if (exactSubset && exactSubset.length > 0) {
    fileItem.isAiCombined = exactSubset.length > 1;
    fileItem.aiCombinedCount = exactSubset.length;

    exactSubset.forEach(s => {
      const cxMonto = Number(s.monto_a_pagar || s.monto) || 0;
      reconciliationsMap.value[fileItem.id].cirugias.push({
        id: s.id,
        paciente: s.paciente,
        medico: s.medico,
        lugar_cirugia: s.lugar_cirugia,
        fecha_cirugia: s.fecha_cirugia,
        totalCx: cxMonto,
        esDividido: false,
        parte1: cxMonto,
        parte2: 0
      });
    });
    fileItem.saldoPendienteInterno = 0;
    saveDraftDebounced();
    return;
  }

  // 2. Asignación secuencial (FIFO) cuando no existe combinación exacta (pagos parciales / saldos)
  let remaining = transferMonto;
  fileItem.isAiCombined = false;
  fileItem.aiCombinedCount = 0;

  for (const s of instSurgeries) {
    if (remaining <= 0) break;
    const cxMonto = Number(s.monto_a_pagar || s.monto) || 0;
    if (cxMonto <= 0) continue; // No auto-imputar cirugías sin monto fijado
    const allocated = Math.min(remaining, cxMonto);
    if (allocated <= 0) continue;
    
    reconciliationsMap.value[fileItem.id].cirugias.push({
      id: s.id,
      paciente: s.paciente,
      medico: s.medico,
      lugar_cirugia: s.lugar_cirugia,
      fecha_cirugia: s.fecha_cirugia,
      totalCx: cxMonto,
      esDividido: allocated < cxMonto,
      parte1: allocated,
      parte2: Math.max(0, cxMonto - allocated)
    });
    remaining -= allocated;
  }

  fileItem.saldoPendienteInterno = remaining > 0 ? remaining : 0;
  saveDraftDebounced();
};

// CALCULAR HASH SHA-256 DEL ARCHIVO
const computeFileHash = async (file) => {
  const arrayBuffer = await file.arrayBuffer();
  const hashBuffer = await crypto.subtle.digest('SHA-256', arrayBuffer);
  const hashArray = Array.from(new Uint8Array(hashBuffer));
  return hashArray.map(b => b.toString(16).padStart(2, '0')).join('');
};

// AUTO-GUARDADO DE BORRADOR
let saveTimeout = null;
const saveDraftDebounced = () => {
  saveStatus.value = 'saving';
  if (saveTimeout) clearTimeout(saveTimeout);

  saveTimeout = setTimeout(async () => {
    try {
      const serializableFiles = files.value.map(f => ({
        id: f.id,
        name: f.name,
        size: f.size,
        type: f.type,
        fileHash: f.fileHash,
        fileBase64: f.fileBase64 || '',
        uploadedObjectKey: f.uploadedObjectKey || null,
        status: f.status,
        isConfirmed: f.isConfirmed || false,
        saldoPendienteInterno: f.saldoPendienteInterno || 0,
        observaciones: f.observaciones || '',
        extractedData: f.extractedData,
        matchedInstrumentador: f.matchedInstrumentador,
        matchType: f.matchType,
        titularAprendido: f.titularAprendido || '',
        isDuplicate: f.isDuplicate || false,
        duplicateOrderInfo: f.duplicateOrderInfo || null,
        selectedInstrumentadorDni: f.selectedInstrumentadorDni,
        isCached: f.isCached || false
      }));

      const draftPayload = {
        updatedAt: new Date().toISOString(),
        libroMayorFileName: libroMayorFileName.value,
        libroMayorPeriodo: libroMayorPeriodo.value,
        libroMayorSummary: libroMayorSummary.value,
        isLibroMayorSkipped: isLibroMayorSkipped.value,
        files: serializableFiles,
        reconciliationsMap: reconciliationsMap.value,
        activeFileId: activeFileId.value
      };

      localStorage.setItem(LOCAL_STORAGE_DRAFT_KEY, JSON.stringify(draftPayload));

      const { data: { user } } = await supabase.auth.getUser();
      if (user) {
        await supabase.from('conciliacion_borradores').upsert({
          user_id: user.id,
          session_key: 'default_draft',
          libro_mayor_filename: libroMayorFileName.value,
          libro_mayor_summary: libroMayorSummary.value,
          is_libro_mayor_skipped: isLibroMayorSkipped.value,
          files_data: serializableFiles,
          reconciliations_map: reconciliationsMap.value,
          active_file_id: activeFileId.value,
          updated_at: new Date().toISOString()
        }, { onConflict: 'user_id,session_key' });
      }

      saveStatus.value = 'saved';
    } catch (err) {
      console.warn("Error autoguardando borrador:", err);
      saveStatus.value = 'saved';
    }
  }, 400);
};

// COMPROBAR Y RECUPERAR BORRADOR AL INICIAR
const checkForExistingDraft = async () => {
  try {
    let draftData = null;

    const localRaw = localStorage.getItem(LOCAL_STORAGE_DRAFT_KEY);
    if (localRaw) {
      draftData = JSON.parse(localRaw);
    }

    if (!draftData) {
      const { data: { user } } = await supabase.auth.getUser();
      if (user) {
        const { data: remoteDraft } = await supabase
          .from('conciliacion_borradores')
          .select('*')
          .eq('user_id', user.id)
          .eq('session_key', 'default_draft')
          .maybeSingle();

        if (remoteDraft && remoteDraft.files_data && remoteDraft.files_data.length > 0) {
          draftData = {
            updatedAt: remoteDraft.updated_at,
            libroMayorFileName: remoteDraft.libro_mayor_filename,
            libroMayorSummary: remoteDraft.libro_mayor_summary,
            isLibroMayorSkipped: remoteDraft.is_libro_mayor_skipped,
            files: remoteDraft.files_data,
            reconciliationsMap: remoteDraft.reconciliations_map,
            activeFileId: remoteDraft.active_file_id
          };
        }
      }
    }

    if (draftData && ((draftData.files && draftData.files.length > 0) || draftData.libroMayorSummary)) {
      pendingDraftData.value = draftData;
      pendingDraftFilesCount.value = draftData.files ? draftData.files.length : 0;
      pendingDraftDate.value = draftData.updatedAt ? new Date(draftData.updatedAt).toLocaleString('es-AR') : '';
      hasPendingDraftBanner.value = true;
    }
  } catch (err) {
    console.warn("Error al verificar borradores:", err);
  }
};

const restoreDraft = () => {
  if (!pendingDraftData.value) return;
  const draft = pendingDraftData.value;

  libroMayorFileName.value = draft.libroMayorFileName || '';
  libroMayorPeriodo.value = draft.libroMayorPeriodo || '';
  libroMayorSummary.value = draft.libroMayorSummary || null;
  isLibroMayorSkipped.value = draft.isLibroMayorSkipped || false;
  files.value = draft.files || [];
  reconciliationsMap.value = draft.reconciliationsMap || {};
  activeFileId.value = draft.activeFileId || (files.value[0]?.id || null);

  isDraftRestored.value = true;
  hasPendingDraftBanner.value = false;
  toast.success("Borrador de conciliación restaurado.");
};

const discardDraft = async () => {
  localStorage.removeItem(LOCAL_STORAGE_DRAFT_KEY);
  hasPendingDraftBanner.value = false;
  pendingDraftData.value = null;

  try {
    const { data: { user } } = await supabase.auth.getUser();
    if (user) {
      await supabase.from('conciliacion_borradores').delete().eq('user_id', user.id);
    }
  } catch (e) {
    console.warn("Error al borrar borrador en DB:", e);
  }
};

const clearDraftStorage = async () => {
  localStorage.removeItem(LOCAL_STORAGE_DRAFT_KEY);
  pendingDraftData.value = null;
  hasPendingDraftBanner.value = false;

  try {
    const { data: { user } } = await supabase.auth.getUser();
    if (user) {
      await supabase.from('conciliacion_borradores').delete().eq('user_id', user.id);
    }
  } catch (e) {
    console.warn("Error al limpiar borrador remoto:", e);
  }
};

const skipLibroMayorStep = () => {
  isLibroMayorSkipped.value = true;
  saveDraftDebounced();
};

const fetchInitialData = async () => {
  try {
    const mapInst = {};

    // 0. Cargar primero la tabla oficial de instrumentadores
    try {
      const { data: dbInst } = await supabase
        .from('instrumentadores')
        .select('dni, nombre_completo');
      if (dbInst) {
        dbInst.forEach(i => {
          if (i.dni) {
            const dniStr = String(i.dni).trim().replace(/\D/g, '');
            if (dniStr) {
              mapInst[dniStr] = {
                dni: dniStr,
                nombre: i.nombre_completo || i.nombre || `Instrumentador ${dniStr}`
              };
            }
          }
        });
      }
    } catch (dbErr) {
      console.warn("No se pudo cargar tabla instrumentadores directamente:", dbErr);
    }

    const { data: instData } = await supabase
      .from('reportes')
      .select('instrumentador_dni, instrumentador, instrumentador_completado')
      .not('instrumentador_dni', 'is', null);

    if (instData) {
      instData.forEach(r => {
        if (r.instrumentador_dni) {
          const dniStr = String(r.instrumentador_dni).trim().replace(/\D/g, '');
          if (dniStr && !mapInst[dniStr]) {
            mapInst[dniStr] = {
              dni: dniStr,
              nombre: r.instrumentador_completado || r.instrumentador
            };
          }
        }
      });
    }
    instrumentadoresOptions.value = Object.values(mapInst);

    // Cargar asociaciones bancarias aprendidas para titulares cruzados
    try {
      const { data: asocData } = await supabase
        .from('conciliacion_asociaciones_bancarias')
        .select('*');
      if (asocData) {
        asociacionesBancariasList.value = asocData;
      }
    } catch (asocErr) {
      console.warn("No se pudieron cargar asociaciones bancarias:", asocErr);
    }

    let combinedList = [];

    // 1. Fetch cirugías pendientes
    const { data: surgData, error: surgErr } = await supabase.rpc('get_todas_cirugias_pendientes');
    if (!surgErr && surgData) {
      combinedList = surgData.map(s => {
        const instName = s.instrumentador_nombre || s.instrumentador_completado || s.instrumentador || '';
        return {
          ...s,
          instrumentador_nombre: instName,
          instrumentador_completado: instName,
          instrumentador: instName,
          esPagada: false
        };
      });

      surgData.forEach(s => {
        const instName = s.instrumentador_nombre || s.instrumentador_completado || s.instrumentador;
        if (s.instrumentador_dni && !mapInst[s.instrumentador_dni] && instName) {
          mapInst[s.instrumentador_dni] = {
            dni: s.instrumentador_dni,
            nombre: instName
          };
        }
      });
      instrumentadoresOptions.value = Object.values(mapInst);
    }

    // 2. Fetch cirugías pagadas/liquidadas desde reportes para permitir verificación
    try {
      const { data: paidData, error: paidErr } = await supabase
        .from('reportes')
        .select('id, paciente, medico, lugar_cirugia, fecha_cirugia, instrumentador_dni, instrumentador, instrumentador_completado, estado')
        .eq('estado', 'Pagado')
        .order('fecha_cirugia', { ascending: false })
        .limit(300);

      if (!paidErr && paidData) {
        const existingIds = new Set(combinedList.map(s => s.id));
        paidData.forEach(p => {
          if (!existingIds.has(p.id)) {
            const instName = p.instrumentador_completado || p.instrumentador_nombre || p.instrumentador || '';
            combinedList.push({
              id: p.id,
              paciente: p.paciente || 'Sin nombre',
              medico: p.medico || '',
              lugar_cirugia: p.lugar_cirugia || '',
              fecha_cirugia: p.fecha_cirugia,
              instrumentador_dni: p.instrumentador_dni,
              instrumentador_nombre: instName,
              instrumentador_completado: instName,
              instrumentador: instName,
              monto_a_pagar: 0,
              monto: 0,
              estado: p.estado || 'Pagado',
              pago_id: null,
              esPagada: true
            });
          }
        });
      }
    } catch (e) {
      console.warn("No se pudieron consultar cirugías pagadas adicionales:", e);
    }

    allPendingSurgeries.value = combinedList;

    // Re-evaluar duplicados, titulares aprendidos y cirugías
    files.value.forEach(f => {
      checkDuplicateTransfer(f);
      tryMatchWithAsociacionesBancarias(f);
      if (f.status === 'success' && f.matchedInstrumentador) {
        autoMatchSurgeriesForFile(f);
      }
    });
  } catch (err) {
    console.warn("Error cargando datos iniciales:", err);
  }
};

const isExcelFile = (file) => {
  if (!file) return false;
  const name = (file.name || '').toLowerCase();
  return (
    name.endsWith('.xlsx') ||
    name.endsWith('.xls') ||
    name.endsWith('.csv') ||
    name.endsWith('.xlsb') ||
    file.type === 'application/vnd.ms-excel' ||
    file.type === 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet' ||
    file.type === 'text/csv'
  );
};

const processExcelFile = (file) => {
  if (!file) return;
  const fileName = file.name;
  const reader = new FileReader();

  reader.onload = (event) => {
    try {
      const data = new Uint8Array(event.target.result);
      const workbook = XLSX.read(data, { type: 'array' });
      const firstSheetName = workbook.SheetNames[0];
      const worksheet = workbook.Sheets[firstSheetName];

      const rawRows = XLSX.utils.sheet_to_json(worksheet, { header: 1, defval: '' });

      if (!rawRows || rawRows.length === 0) {
        throw new Error("El archivo Excel está vacío.");
      }

      const normalizeStr = (str) => {
        if (!str) return '';
        return String(str)
          .toLowerCase()
          .trim()
          .normalize("NFD")
          .replace(/[\u0300-\u036f]/g, "");
      };

      let headerRowIndex = -1;
      let colMap = { nombre: -1, cuit: -1, haber: -1, debe: -1, concepto: -1, observacion: -1, numero: -1 };
      let detectedPeriod = '';

      for (let r = 0; r < Math.min(10, rawRows.length); r++) {
        const rowCells = rawRows[r];
        if (!Array.isArray(rowCells)) continue;
        const rowText = rowCells.map(c => String(c || '').trim()).join(' ');
        const norm = normalizeStr(rowText);
        if (norm.includes('fecha desde') || norm.includes('fecha hasta')) {
          const matchDates = rowText.match(/\d{1,2}\/\d{1,2}\/\d{2,4}/g);
          if (matchDates && matchDates.length >= 2) {
            detectedPeriod = `${matchDates[0]} al ${matchDates[1]}`;
          } else if (matchDates && matchDates.length === 1) {
            detectedPeriod = detectedPeriod ? `${detectedPeriod} al ${matchDates[0]}` : matchDates[0];
          }
        }
      }
      libroMayorPeriodo.value = detectedPeriod;

      for (let r = 0; r < Math.min(30, rawRows.length); r++) {
        const rowCells = rawRows[r];
        if (!Array.isArray(rowCells)) continue;

        let tempColMap = { nombre: -1, cuit: -1, haber: -1, debe: -1, concepto: -1, observacion: -1, numero: -1 };

        rowCells.forEach((cell, colIdx) => {
          const norm = normalizeStr(cell);
          if (!norm) return;

          if (norm.includes('nombre') || norm.includes('contacto') || norm.includes('titular') || norm.includes('beneficiario')) {
            tempColMap.nombre = colIdx;
          } else if (norm.includes('cuit') || norm.includes('cuil')) {
            tempColMap.cuit = colIdx;
          } else if (norm.includes('haber') || norm === 'monto' || norm === 'importe' || norm === 'total') {
            tempColMap.haber = colIdx;
          } else if (norm.includes('debe')) {
            tempColMap.debe = colIdx;
          } else if (norm.includes('concepto')) {
            tempColMap.concepto = colIdx;
          } else if (norm.includes('observacion') || norm.includes('referencia') || norm.includes('nota')) {
            tempColMap.observacion = colIdx;
          } else if (norm.includes('numero') || norm.includes('nro')) {
            tempColMap.numero = colIdx;
          }
        });

        if (tempColMap.nombre !== -1 && (tempColMap.haber !== -1 || tempColMap.debe !== -1)) {
          headerRowIndex = r;
          colMap = tempColMap;
          break;
        }
      }

      if (headerRowIndex === -1) {
        toast.error("No se pudo reconocer el formato de la Planilla ERP. Verifique los encabezados 'Nombre' y 'Haber'.");
        return;
      }

      const grouped = {};
      let totalLiquidacionesCount = 0;
      let totalMontoSum = 0;

      for (let i = headerRowIndex + 1; i < rawRows.length; i++) {
        const row = rawRows[i];
        if (!Array.isArray(row) || row.length === 0) continue;

        const rawNombre = String(row[colMap.nombre] || '').trim();
        const rawConcepto = colMap.concepto !== -1 ? String(row[colMap.concepto] || '').trim() : '';
        const rawObs = colMap.observacion !== -1 ? String(row[colMap.observacion] || '').trim() : '';
        const rawCuit = colMap.cuit !== -1 ? String(row[colMap.cuit] || '').replace(/\D/g, '') : '';

        const combinedCheckText = normalizeStr(`${rawNombre} ${rawConcepto} ${rawObs}`);
        if (
          combinedCheckText.includes('totales acumulados') ||
          combinedCheckText.includes('saldo final') ||
          combinedCheckText.includes('total acumulado') ||
          combinedCheckText.includes('subtotal') ||
          combinedCheckText.includes('pagina ') ||
          combinedCheckText === 'totales' ||
          combinedCheckText === 'total'
        ) {
          continue;
        }

        let rawVal = colMap.haber !== -1 ? row[colMap.haber] : '';
        if ((rawVal === '' || rawVal === 0 || rawVal === undefined) && colMap.debe !== -1) {
          rawVal = row[colMap.debe];
        }

        const monto = parseImporteMonetario(rawVal);

        if (rawNombre && monto > 0) {
          const key = rawCuit || rawNombre.toLowerCase();
          const descripcionStr = [rawConcepto, rawObs].filter(Boolean).join(' - ');

          if (!grouped[key]) {
            grouped[key] = {
              instrumentadorNombre: rawNombre,
              cuitCuil: rawCuit,
              totalEsperado: 0,
              liquidaciones: []
            };
          }

          grouped[key].totalEsperado += monto;
          grouped[key].liquidaciones.push({
            monto,
            descripcion: descripcionStr,
            refErpCx: descripcionStr.match(/cx\s*\d+/i)?.[0] || ''
          });

          totalLiquidacionesCount++;
          totalMontoSum += monto;
        }
      }

      const resultList = Object.values(grouped);

      if (resultList.length === 0 || totalLiquidacionesCount === 0) {
        toast.error("El archivo no posee liquidaciones válidas.");
        return;
      }

      libroMayorFileName.value = fileName;
      libroMayorSummary.value = resultList;
      isLibroMayorSkipped.value = false;

      toast.success(`Planilla ERP importada: ${resultList.length} instrumentadores (${totalLiquidacionesCount} liquidaciones).`);

      reprocessMatchingWithLibroMayor();
      saveDraftDebounced();
    } catch (err) {
      console.error("Error procesando Excel:", err);
      toast.error("Error al leer la Planilla ERP.");
    }
  };

  reader.readAsArrayBuffer(file);
};

const handleExcelUpload = (e) => {
  const file = e.target.files?.[0];
  if (!file) return;

  if (isExcelFile(file)) {
    processExcelFile(file);
  } else {
    toast.warning("El archivo seleccionado no es un Excel (.xlsx, .xls, .csv). Se procesará como comprobante de pago.");
    processMultipleFiles([file]);
  }
  e.target.value = '';
};

const triggerFileInput = () => {
  fileInputRef.value?.click();
};

const handleFileInputChange = (e) => {
  if (e.target.files && e.target.files.length > 0) {
    const all = Array.from(e.target.files);
    const excelFiles = all.filter(isExcelFile);
    const receiptFiles = all.filter(f => !isExcelFile(f));

    if (excelFiles.length > 0) {
      processExcelFile(excelFiles[0]);
    }
    if (receiptFiles.length > 0) {
      processMultipleFiles(receiptFiles);
    }
    e.target.value = '';
  }
};

const handleFileDrop = (e) => {
  isDragging.value = false;
  if (e.dataTransfer.files && e.dataTransfer.files.length > 0) {
    const all = Array.from(e.dataTransfer.files);
    const excelFiles = all.filter(isExcelFile);
    const receiptFiles = all.filter(f => !isExcelFile(f));

    if (excelFiles.length > 0) {
      processExcelFile(excelFiles[0]);
    }
    if (receiptFiles.length > 0) {
      processMultipleFiles(receiptFiles);
    }
  }
};

const processMultipleFiles = async (rawFiles) => {
  for (const rawFile of rawFiles) {
    const fileId = 'file_' + Math.random().toString(36).substring(2, 9);
    const item = ref({
      id: fileId,
      rawFile,
      name: rawFile.name,
      size: rawFile.size,
      type: rawFile.type,
      fileHash: '',
      uploadedObjectKey: null,
      isCached: false,
      isConfirmed: false,
      saldoPendienteInterno: 0,
      observaciones: '',
      status: 'processing',
      progress: 0,
      extractedData: null,
      matchedInstrumentador: null,
      matchType: 'desconocido',
      selectedInstrumentadorDni: '',
      rememberRule: true,
      error: null
    });

    files.value.push(item.value);
    reconciliationsMap.value[fileId] = { cirugias: [] };

    processSingleFileWithCacheAndIa(item.value);
  }
};

const processSingleFileWithCacheAndIa = async (item) => {
  try {
    const hash = await computeFileHash(item.rawFile);
    item.fileHash = hash;

    if (inFlightHashes.has(hash)) {
      console.log("Comprobante con mismo hash ya está procesándose:", hash);
    }
    inFlightHashes.add(hash);

    const { data: cached } = await supabase
      .from('conciliacion_cache_comprobantes')
      .select('extracted_data, matched_instrumentador, match_type')
      .eq('file_hash', hash)
      .maybeSingle();

    const hasUsefulCache =
      cached?.extracted_data &&
      cached.extracted_data.metodo !== 'ninguno' &&
      (Number(cached.extracted_data.monto_transferido || 0) > 0 || Boolean(cached.extracted_data.destinatario_nombre));

    if (hasUsefulCache) {
      console.log("✓ Reutilizando extracción desde caché SHA-256 para:", item.name);
      item.extractedData = cached.extracted_data;
      item.matchedInstrumentador = cached.matched_instrumentador;
      item.matchType = cached.match_type || 'cache_sha256';
      item.isCached = true;
      item.status = 'success';

      checkDuplicateTransfer(item);
      tryMatchWithAsociacionesBancarias(item);
      tryMatchWithLibroMayor(item);
      if (item.matchedInstrumentador) {
        autoMatchSurgeriesForFile(item);
        uploadComprobanteToR2(item).catch(err => console.warn("Subida diferida a R2:", err));
      }
      saveDraftDebounced();
      return;
    }

    const base64 = await fileToBase64(item.rawFile);
    item.fileBase64 = base64;

    const { data, error: fnErr } = await supabase.functions.invoke('procesar-comprobante-ia', {
      body: {
        fileBase64: base64,
        mimeType: item.type,
        fileName: item.name
      }
    });

    if (fnErr) throw fnErr;
    if (!data.success) throw new Error(data.error || "No se pudo procesar el comprobante.");

    item.extractedData = data.extractedData;
    item.matchedInstrumentador = data.matchedInstrumentador;
    item.matchType = data.matchType;
    item.status = 'success';

    checkDuplicateTransfer(item);
    tryMatchWithAsociacionesBancarias(item);
    tryMatchWithLibroMayor(item);
    if (item.matchedInstrumentador) {
      autoMatchSurgeriesForFile(item);
      uploadComprobanteToR2(item).catch(err => console.warn("Subida diferida a R2:", err));
    }

    const hasUsefulExtraction =
      data.extractedData &&
      data.extractedData.metodo !== 'ninguno' &&
      (Number(data.extractedData.monto_transferido || 0) > 0 || Boolean(data.extractedData.destinatario_nombre));

    if (hasUsefulExtraction) {
      try {
        await supabase.from('conciliacion_cache_comprobantes').upsert({
          file_hash: hash,
          file_name: item.name,
          extracted_data: data.extractedData,
          matched_instrumentador: data.matchedInstrumentador,
          match_type: data.matchType
        }, { onConflict: 'file_hash' });
      } catch (cacheErr) {
        console.warn("Error guardando en caché Supabase:", cacheErr);
      }
    }

    saveDraftDebounced();
  } catch (err) {
    console.error(`Error procesando ${item.name}:`, err);
    item.status = 'error';
    item.error = err.message;
    saveDraftDebounced();
  } finally {
    if (item.fileHash) {
      inFlightHashes.delete(item.fileHash);
    }
  }
};

const showOssumLoteModal = ref(false);
const ossumLotesLoading = ref(false);
const ossumLotesRawItems = ref([]);
const manualOssumLoteInput = ref('');

const ossumLotesResumen = computed(() => {
  const map = new Map();
  for (const liq of ossumLotesRawItems.value) {
    if (String(liq.state || '').toLowerCase() === 'anulada') continue;
    const pending = Number(liq.pendingAmount ?? liq.totalAmount ?? 0);
    if (pending <= 0 || !liq.loteNumero) continue;
    const key = String(liq.loteNumero).trim();
    if (!map.has(key)) {
      map.set(key, { loteNumero: key, count: 0, doctors: 0, instrumentators: 0, totalPending: 0 });
    }
    const entry = map.get(key);
    entry.count++;
    entry.totalPending += pending;
    if (liq.kind === 'doctor') entry.doctors++;
    else entry.instrumentators++;
  }
  return Array.from(map.values());
});

const openOssumLoteSelector = async () => {
  showOssumLoteModal.value = true;
  ossumLotesLoading.value = true;
  try {
    const { data, error } = await supabase.functions.invoke('ossum-liquidaciones', {
      body: { state: 'Confirmada', kind: 'all', take: 200 },
    });
    if (error) throw error;
    ossumLotesRawItems.value = Array.isArray(data?.data?.items) ? data.data.items : [];
  } catch (err) {
    toast.error(`Error consultando OSSUM COR: ${err.message}`);
  } finally {
    ossumLotesLoading.value = false;
  }
};

const conciliarLoteDesdeTab = async (loteNumero) => {
  await importarLoteOssum(loteNumero);
  activeMainTab.value = 'conciliador';
};

const importarLoteOssum = async (loteInput) => {
  const loteNumero = String(loteInput || '').trim().toUpperCase();
  if (!loteNumero) return;
  ossumLotesLoading.value = true;
  try {
    const { data, error } = await supabase.functions.invoke('ossum-liquidaciones', {
      body: { lote: loteNumero, kind: 'all', state: 'Confirmada', take: 200 },
    });
    if (error) throw error;
    const items = (Array.isArray(data?.data?.items) ? data.data.items : []).filter(
      (l) => String(l.state || '').toLowerCase() !== 'anulada' && Number(l.pendingAmount ?? l.totalAmount ?? 0) > 0
    );

    if (items.length === 0) {
      toast.warning(`No hay liquidaciones sin saldar en ${loteNumero}.`);
      return;
    }

    // Agrupar por profesional (CUIT / CBU / nombre) combinando Médico + Instrumentador si coinciden
    const byProf = new Map();
    for (const liq of items) {
      const cuitDigits = String(liq.cuit || '').replace(/\D/g, '');
      const cbuDigits = String(liq.cbu || '').replace(/\D/g, '');
      const nameKey = String(liq.professionalName || '').trim().toLowerCase();
      const groupKey = cuitDigits || cbuDigits || nameKey || liq.numero;

      if (!byProf.has(groupKey)) {
        byProf.set(groupKey, {
          instrumentadorNombre: liq.professionalName || 'Profesional OSSUM',
          cuitCuil: cuitDigits,
          cbu: cbuDigits,
          alias: String(liq.alias || '').trim().toLowerCase(),
          totalEsperado: 0,
          ossumLiquidaciones: [],
        });
      }
      const entry = byProf.get(groupKey);
      const pending = Number(liq.pendingAmount ?? liq.totalAmount ?? 0);
      entry.totalEsperado += pending;
      entry.ossumLiquidaciones.push({
        numero: liq.numero,
        loteNumero: liq.loteNumero || loteNumero,
        kind: liq.kind || 'instrumentator',
        pendingAmount: pending,
        totalAmount: Number(liq.totalAmount || 0),
        fees: Array.isArray(liq.fees) ? liq.fees : [],
      });
    }

    const resultList = Array.from(byProf.values());
    libroMayorFileName.value = `OSSUM ${loteNumero}`;
    libroMayorPeriodo.value = loteNumero;
    libroMayorSummary.value = resultList;
    isLibroMayorSkipped.value = false;
    showOssumLoteModal.value = false;

    toast.success(`Lote ${loteNumero} importado: ${resultList.length} destinatarios (${items.length} liquidaciones).`);
    reprocessMatchingWithLibroMayor();
    saveDraftDebounced();
  } catch (err) {
    toast.error(`No se pudo importar ${loteNumero}: ${err.message}`);
  } finally {
    ossumLotesLoading.value = false;
  }
};

const notifyOssumLiquidationsPaid = async ({ fileItem, objectKey, totalPaid }) => {
  const liqs = fileItem?.matchedInstrumentador?.ossumLiquidaciones;
  if (!Array.isArray(liqs) || liqs.length === 0) return;

  const r2Base = (import.meta.env.VITE_R2_PUBLIC_URL || '').replace(/\/+$/, '');
  const receiptUrl = objectKey && r2Base ? `${r2Base}/${objectKey}` : null;

  // Atribuir únicamente a las liquidaciones correspondientes a las cirugías vinculadas en este comprobante
  const linkedCirugias = reconciliationsMap.value[fileItem.id]?.cirugias || [];
  const amtByLiq = new Map();
  for (const c of linkedCirugias) {
    const num = c.ossumLiqNumero || (String(c.medico || '').startsWith('LIQ-') ? String(c.medico).trim() : null);
    if (num) {
      amtByLiq.set(num, (amtByLiq.get(num) || 0) + (Number(c.parte1) || 0));
    }
  }

  let remaining = Number(totalPaid || 0);
  let sentCount = 0;

  for (const liq of liqs) {
    let targetAmt = 0;
    if (amtByLiq.size > 0) {
      targetAmt = Number(amtByLiq.get(liq.numero) || 0);
    } else {
      targetAmt = remaining > 0 ? Math.min(remaining, Number(liq.pendingAmount || liq.totalAmount || 0)) : Number(liq.pendingAmount || liq.totalAmount || 0);
      remaining = Math.max(0, remaining - targetAmt);
    }
    if (targetAmt <= 0) continue;

    const { data, error } = await supabase.functions.invoke('ossum-liquidaciones', {
      body: {
        action: 'cobrar',
        liquidation_numero: liq.numero,
        lote_numero: liq.loteNumero,
        kind: liq.kind,
        paid_amount: targetAmt,
        paid_at: fileItem.extractedData?.fecha || new Date().toISOString(),
        operation_number: fileItem.extractedData?.numero_operacion || null,
        receipt_url: receiptUrl,
      },
    });
    if (!error && data?.success) {
      sentCount++;
    } else if (data?.pendingOssumEndpoint) {
      toast.warning(`OSSUM COR aún no desplegó /liquidaciones/cobrar (${liq.numero}).`);
    }
  }

  if (sentCount > 0) {
    toast.success(`✅ ${sentCount} liquidación(es) marcadas como "cobrada" en OSSUM COR.`);
  }
};

const tryMatchWithLibroMayor = (item) => {
  if (!libroMayorSummary.value || !item.extractedData) return;

  const cuit = item.extractedData.destinatario_cuit_cuil ? item.extractedData.destinatario_cuit_cuil.replace(/\D/g, '') : '';
  const cbuAliasRaw = String(item.extractedData.destinatario_cbu_alias || '').trim();
  const cbuDigits = cbuAliasRaw.replace(/\D/g, '');
  const aliasNorm = cbuAliasRaw.toLowerCase();
  const monto = item.extractedData.monto_transferido || 0;
  const nombre = item.extractedData.destinatario_nombre ? item.extractedData.destinatario_nombre.toLowerCase() : '';

  const erpMatch = libroMayorSummary.value.find(lm => {
    const matchCuit = cuit && lm.cuitCuil && lm.cuitCuil === cuit;
    const matchCbu = cbuDigits.length >= 20 && lm.cbu && lm.cbu === cbuDigits;
    const matchAlias = aliasNorm && lm.alias && lm.alias === aliasNorm;
    const matchNombreMonto = nombre && lm.instrumentadorNombre.toLowerCase().includes(nombre) && Math.abs(lm.totalEsperado - monto) < 1;
    return matchCuit || matchCbu || matchAlias || matchNombreMonto;
  });

  if (erpMatch) {
    const normErpName = erpMatch.instrumentadorNombre.toLowerCase().normalize("NFD").replace(/[\u0300-\u036f]/g, "").trim();
    const hasOnlyDoctor = Array.isArray(erpMatch.ossumLiquidaciones) && erpMatch.ossumLiquidaciones.every(l => l.kind === 'doctor');
    const instGiq = hasOnlyDoctor
      ? null
      : instrumentadoresOptions.value.find(i => {
          const optName = (i.nombre || '').toLowerCase().normalize("NFD").replace(/[\u0300-\u036f]/g, "").trim();
          return optName === normErpName || (optName.length > 3 && (optName.includes(normErpName) || normErpName.includes(optName)));
        });

    if (instGiq && instGiq.dni) {
      item.matchedInstrumentador = {
        dni: String(instGiq.dni).replace(/\D/g, ''),
        nombre: instGiq.nombre || erpMatch.instrumentadorNombre,
        ...(erpMatch.ossumLiquidaciones ? { ossumLiquidaciones: erpMatch.ossumLiquidaciones } : {}),
      };
      item.matchType = erpMatch.ossumLiquidaciones ? 'ossum_lote' : 'libro_mayor';
    } else if (Array.isArray(erpMatch.ossumLiquidaciones) && erpMatch.ossumLiquidaciones.length > 0) {
      item.matchedInstrumentador = {
        dni: `ossum:${erpMatch.cuitCuil || normErpName}`,
        nombre: erpMatch.instrumentadorNombre,
        isOssumOnly: true,
        ossumLiquidaciones: erpMatch.ossumLiquidaciones,
      };
      item.matchType = 'ossum_lote';
    } else {
      item.matchedInstrumentador = null;
      item.matchType = 'unmatched';
    }
  }
};

const reprocessMatchingWithLibroMayor = () => {
  files.value.forEach(item => {
    if (item.status === 'success') {
      tryMatchWithLibroMayor(item);
      if (item.matchedInstrumentador) {
        autoMatchSurgeriesForFile(item);
        uploadComprobanteToR2(item).catch(err => console.warn("Subida diferida a R2:", err));
      }
    }
  });
};

const fileToBase64 = (file) => {
  return new Promise((resolve, reject) => {
    const reader = new FileReader();
    reader.readAsDataURL(file);
    reader.onload = () => {
      const result = reader.result.toString();
      const base64Clean = result.substring(result.indexOf(',') + 1);
      resolve(base64Clean);
    };
    reader.onerror = error => reject(error);
  });
};

const setActiveFile = (item) => {
  if (!item || !item.id) return;
  activeFileId.value = item.id;
  saveDraftDebounced();
};

const addSurgeryToActiveDirect = (surg) => {
  if (!activeFileId.value) return;
  if (!reconciliationsMap.value[activeFileId.value]) {
    reconciliationsMap.value[activeFileId.value] = { cirugias: [] };
  }
  const list = reconciliationsMap.value[activeFileId.value].cirugias;

  const totalCxVal = Number(surg.monto_a_pagar || surg.monto) || 0;
  
  let allocated = 0;
  if (targetPreallocatedAmount.value > 0) {
    allocated = targetPreallocatedAmount.value;
  } else if (activeSaldoPendiente.value > 0) {
    allocated = activeSaldoPendiente.value;
  } else {
    allocated = totalCxVal > 0 ? totalCxVal : activeTransferMonto.value;
  }

  list.push({
    id: surg.id,
    paciente: surg.paciente,
    medico: surg.medico,
    lugar_cirugia: surg.lugar_cirugia,
    fecha_cirugia: surg.fecha_cirugia,
    totalCx: totalCxVal,
    esDividido: false,
    parte1: allocated,
    parte2: 0
  });

  toast.info(`Cirugía de ${surg.paciente} vinculada ($${formatNumber(allocated)}). Podés editar el monto libremente.`);
  targetPreallocatedAmount.value = 0;
  saveDraftDebounced();
};

const removeCirugiaFromActive = (index) => {
  if (!activeFileId.value) return;
  reconciliationsMap.value[activeFileId.value].cirugias.splice(index, 1);
  saveDraftDebounced();
};

const handleDividirToggle = (item) => {
  if (!item.esDividido) {
    item.parte1 = item.totalCx;
    item.parte2 = 0;
  } else {
    item.parte1 = Math.round(item.totalCx / 2);
    item.parte2 = item.totalCx - item.parte1;
  }
  saveDraftDebounced();
};

const clearAllFiles = () => {
  files.value.forEach(f => {
    if (f._objectUrl) {
      try {
        URL.revokeObjectURL(f._objectUrl);
        f._objectUrl = null;
      } catch (e) {}
    }
  });
  files.value = [];
  activeFileId.value = null;
  reconciliationsMap.value = {};
  showImputacionModal.value = false;
  saveDraftDebounced();
};

const confirmarConciliacion = () => {
  if (activeCirugias.value.length === 0) {
    toast.error("Vincular al menos 1 cirugía para registrar la conciliación.");
    return;
  }

  const rawInst = activeFile.value?.matchedInstrumentador;
  const sanitizedInst = sanitizeMatchedInstrumentador(rawInst);

  if (!sanitizedInst || !sanitizedInst.dni) {
    toast.error(`⚠️ El instrumentador "${rawInst?.nombre || 'asignado'}" no está vinculado a un DNI registrado en la base de datos. Hacé clic en "🔍 Asignar..." para vincularlo a un profesional con DNI válido.`);
    return;
  }

  // 1. Detectar si hay cirugías con monto $0 asignado
  const zeroList = activeCirugias.value.filter(c => (Number(c.parte1) || 0) <= 0);
  if (zeroList.length > 0) {
    zeroAmountSurgeriesList.value = zeroList;
    showZeroAmountModal.value = true;
    return;
  }

  // 2. Si todas tienen monto > 0, proceder normalmente
  ejecutarConfirmacionConciliacion(false);
};

const handleConfirmExcludeZero = () => {
  showZeroAmountModal.value = false;
  if (activeFileId.value && reconciliationsMap.value[activeFileId.value]) {
    reconciliationsMap.value[activeFileId.value].cirugias = reconciliationsMap.value[activeFileId.value].cirugias.filter(c => (Number(c.parte1) || 0) > 0);
  }
  if (activeCirugias.value.length === 0) {
    toast.warning("No quedaron cirugías con importe mayor a $0 para conciliar.");
    return;
  }
  ejecutarConfirmacionConciliacion(false);
};

const handleConfirmAllowZero = () => {
  showZeroAmountModal.value = false;
  ejecutarConfirmacionConciliacion(true);
};

const ejecutarConfirmacionConciliacion = async (allowZero = false) => {
  const rawInst = activeFile.value?.matchedInstrumentador;
  const sanitizedInst = sanitizeMatchedInstrumentador(rawInst);
  if (!sanitizedInst || !sanitizedInst.dni) return;

  activeFile.value.matchedInstrumentador = sanitizedInst;

  // Filtrar cirugías según decisión
  const targetCirugias = allowZero 
    ? activeCirugias.value 
    : activeCirugias.value.filter(c => (Number(c.parte1) || 0) > 0);

  if (targetCirugias.length === 0) {
    toast.error("No hay cirugías con importe válido para conciliar.");
    return;
  }

  isSubmitting.value = true;
  try {
    // 1. Subida segura y obligatoria del comprobante a Cloudflare R2 si existe archivo
    let objectKey = activeFile.value?.uploadedObjectKey || null;
    if (!objectKey && activeFile.value) {
      try {
        objectKey = await uploadComprobanteToR2(activeFile.value);
      } catch (uploadErr) {
        console.error("Error al subir comprobante a Cloudflare R2:", uploadErr);
        toast.error(`⚠️ No se pudo subir el comprobante digital a Cloudflare R2: ${uploadErr.message}`);
        isSubmitting.value = false;
        return;
      }
    }

    const notasConciliacion = [
      `[CONCILIACIÓN DE PAGOS] ${activeFile.value.extractedData?.destinatario_nombre || ''}`,
      libroMayorPeriodo.value ? `Período ERP: ${libroMayorPeriodo.value}` : '',
      `Ref Operación: ${activeFile.value.extractedData?.numero_operacion || 'Comprobante Conciliado'}`,
      activeSaldoPendiente.value > 0 ? `⚠️ Saldo Pendiente Interno Registrado: $${formatNumber(activeSaldoPendiente.value)}` : 'Saldo $0 exacto',
      activeFile.value.observaciones ? `Notas: ${activeFile.value.observaciones}` : ''
    ].filter(Boolean).join(' | ');

    const isOssumOnly = Boolean(
      activeFile.value?.matchedInstrumentador?.isOssumOnly ||
      String(activeFile.value?.matchedInstrumentador?.dni || '').startsWith('ossum:')
    );

    let newOrdenId = null;
    const giqTargetCirugias = targetCirugias.filter(c => !c.isOssumOnly && !String(c.id).startsWith('ossum-'));
    if (!isOssumOnly && giqTargetCirugias.length > 0) {
      const ordenDePago = {
        monto_total_general: activeAsignadoMonto.value,
        comprobante_object_key: objectKey,
        notas: notasConciliacion,
        pagos: [
          {
            instrumentador_dni: activeFile.value.matchedInstrumentador.dni,
            monto_total_instrumentador: activeAsignadoMonto.value,
            cirugias: giqTargetCirugias.map(c => ({
              id: c.id,
              monto: Number(c.parte1) || 0
            }))
          }
        ]
      };

      const { data, error: rpcErr } = await supabase.rpc('registrar_orden_de_pago', { p_orden: ordenDePago });
      if (rpcErr) throw rpcErr;
      newOrdenId = data;
    }

    if (activeFile.value) {
      activeFile.value.isConfirmed = true;
      activeFile.value.saldoPendienteInterno = activeSaldoPendiente.value;
      activeFile.value.uploadedObjectKey = objectKey;
    }

    // Notificar estado sanitizado "cobrada" hacia OSSUM COR
    await notifyOssumLiquidationsPaid({
      fileItem: activeFile.value,
      objectKey,
      totalPaid: activeAsignadoMonto.value || activeTransferMonto.value,
    });

    // Notificación automática al instrumentador (Resend Email + Web Push) solo si tiene DNI GIQ
    if (objectKey && !isOssumOnly && activeFile.value?.matchedInstrumentador?.dni) {
      const nombresPacientes = Array.isArray(targetCirugias)
        ? targetCirugias.map(c => {
            const pName = c.paciente_nombre || c.paciente || '';
            const instName = c.institucion || c.sanatorio ? `(${c.institucion || c.sanatorio})` : '';
            return [pName, instName].filter(Boolean).join(' ') || 'Cirugía realizada';
          })
        : [];

      notificarComprobanteAInstrumentador({
        instrumentadorDni: activeFile.value.matchedInstrumentador.dni,
        instrumentadorNombre: activeFile.value.matchedInstrumentador.nombre_completo || activeFile.value.matchedInstrumentador.nombre || activeFile.value.extractedData?.destinatario_nombre,
        instrumentadorEmail: activeFile.value.matchedInstrumentador.email,
        montoTotal: activeAsignadoMonto.value,
        fechaEmision: activeFile.value.extractedData?.fecha || new Date().toISOString().split('T')[0],
        cirugiasCount: targetCirugias.length,
        pacientes: nombresPacientes,
        ordenId: newOrdenId,
        comprobanteObjectKey: objectKey
      }).then(res => {
        if (res?.emailSent) {
          toast.info(`📧 Correo de liquidación enviado a ${res.instrumentadorNombre || 'el instrumentador'}.`);
        }
      }).catch(e => console.warn('[NotificacionComprobante] Error silencioso:', e));
    }

    toast.success(`🚀 ¡Conciliación confirmada para ${activeFile.value.matchedInstrumentador.nombre}! ${activeSaldoPendiente.value > 0 ? `(Queda saldo pendiente interno: $${formatNumber(activeSaldoPendiente.value)})` : ''}`);

    showImputacionModal.value = false;

    if (allFilesConfirmed.value) {
      toast.success("🎉 ¡Felicitaciones! Has completado el procesamiento de todo el lote.");
    }

    saveDraftDebounced();
    fetchInitialData();
  } catch (err) {
    console.error("Error al registrar conciliación:", err);
    toast.error(`Error al confirmar conciliación: ${err.message}`);
  } finally {
    isSubmitting.value = false;
  }
};

onMounted(() => {
  fetchInitialData();
  fetchConciliacionesHistorial();
  checkForExistingDraft();
  window.addEventListener('keydown', handleGlobalKeyDown);
});

onUnmounted(() => {
  window.removeEventListener('keydown', handleGlobalKeyDown);
  files.value.forEach(f => {
    if (f._objectUrl) {
      try {
        URL.revokeObjectURL(f._objectUrl);
        f._objectUrl = null;
      } catch (e) {}
    }
  });
});
</script>

<style scoped>
.fade-slide-enter-active,
.fade-slide-leave-active {
  transition: all 0.3s cubic-bezier(0.16, 1, 0.3, 1);
}
.fade-slide-enter-from,
.fade-slide-leave-to {
  opacity: 0;
  transform: translateY(-8px);
}
</style>
