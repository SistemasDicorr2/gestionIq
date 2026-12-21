<!-- src/components/SalidaCajaViewer.vue -->
<template>
  <div
    v-if="salidaPhotos.length > 0"
    class="p-3.5 rounded-2xl bg-blue-50/70 dark:bg-blue-950/30 border border-blue-200/80 dark:border-blue-800/60 space-y-2.5 text-left"
  >
    <div class="flex flex-wrap items-center justify-between gap-2">
      <div class="flex flex-wrap items-center gap-1.5">
        <span class="text-[11px] font-black uppercase tracking-wider text-blue-900 dark:text-blue-200">
          📸 Salida de Caja
        </span>
        <span
          v-for="rem in salidaRemitos"
          :key="rem"
          class="px-2 py-0.5 rounded-md text-[10px] font-mono font-bold bg-white dark:bg-slate-900 text-slate-700 dark:text-slate-200 border border-slate-200 dark:border-slate-700"
        >
          Remito {{ rem }}
        </span>
      </div>

      <button
        type="button"
        @click="emitSalidaPdf"
        :disabled="isExportingPdf"
        class="px-2.5 py-1 rounded-lg text-[11px] font-extrabold bg-blue-600 hover:bg-blue-700 text-white transition-all cursor-pointer disabled:opacity-50"
      >
        {{ isExportingPdf ? 'Generando PDF...' : '📄 Emitir PDF' }}
      </button>
    </div>

    <div class="grid grid-cols-3 sm:grid-cols-4 gap-2">
      <button
        v-for="(photo, pIdx) in salidaPhotos"
        :key="photo.id || pIdx"
        type="button"
        @click="openLightbox(pIdx)"
        class="aspect-square rounded-xl overflow-hidden border border-blue-200/80 dark:border-blue-800/70 bg-slate-100 dark:bg-slate-900 cursor-pointer focus:outline-none focus:ring-2 focus:ring-blue-500"
      >
        <img
          :src="photo.thumbUrl || photo.url"
          alt="Salida de caja"
          class="w-full h-full object-cover hover:scale-105 transition-transform"
          loading="lazy"
        />
      </button>
    </div>

    <VueEasyLightbox
      :visible="lightboxVisible"
      :imgs="lightboxImgs"
      :index="lightboxIndex"
      @hide="lightboxVisible = false"
    />
  </div>
</template>

<script setup>
import { ref, computed, onMounted, watch } from 'vue';
import { supabase } from '../services/supabase';
import { useToast } from 'vue-toastification';
import jsPDF from 'jspdf';
import VueEasyLightbox from 'vue-easy-lightbox';
import 'vue-easy-lightbox/dist/external-css/vue-easy-lightbox.css';

const props = defineProps({
  reporte: { type: Object, required: true },
});

const toast = useToast();
const salidaBatches = ref([]);
const isExportingPdf = ref(false);
const lightboxVisible = ref(false);
const lightboxIndex = ref(0);

const salidaPhotos = computed(() =>
  salidaBatches.value.flatMap((b) => (Array.isArray(b.photos) ? b.photos : []))
);
const salidaRemitos = computed(() =>
  Array.from(new Set(salidaBatches.value.map((b) => b.remitoNumber).filter(Boolean)))
);
const lightboxImgs = computed(() =>
  salidaPhotos.value.map((p) => p.url || p.thumbUrl).filter(Boolean)
);

const openLightbox = (idx) => {
  lightboxIndex.value = idx;
  lightboxVisible.value = true;
};

const formatFecha = (dateString) => {
  if (!dateString) return '—';
  const date = new Date(dateString);
  const adjusted = new Date(date.getTime() + date.getTimezoneOffset() * 60000);
  return adjusted.toLocaleDateString('es-AR', { day: '2-digit', month: '2-digit', year: 'numeric' });
};

const fetchSalidaCaja = async () => {
  if (!props.reporte?.id || !props.reporte?.token) return;
  try {
    const { data, error } = await supabase.functions.invoke('ossum-expedicion-caja', {
      body: {
        reporte_id: props.reporte.id,
        reporte_token: props.reporte.token,
        stage: 'salida',
      },
    });
    if (!error && data?.success) {
      salidaBatches.value = Array.isArray(data.data?.batches) ? data.data.batches : [];
    }
  } catch (err) {
    console.warn('[SalidaCajaViewer] No se pudo consultar salida de caja:', err);
  }
};

const emitSalidaPdf = async () => {
  if (isExportingPdf.value || !props.reporte?.id || !props.reporte?.token) return;
  isExportingPdf.value = true;
  try {
    const { data, error } = await supabase.functions.invoke('ossum-expedicion-caja', {
      body: {
        reporte_id: props.reporte.id,
        reporte_token: props.reporte.token,
        stage: 'salida',
        include_base64: true,
      },
    });
    if (error || !data?.success) throw new Error(error?.message || 'No se pudieron obtener las fotos.');

    const batches = Array.isArray(data.data?.batches) ? data.data.batches : [];
    const photosWithData = batches.flatMap((b) => b.photos || []).filter((p) => p.dataUrl);

    const doc = new jsPDF({ orientation: 'portrait', unit: 'mm', format: 'a4' });
    doc.setFontSize(15);
    doc.text('Districorr · Registro de Salida de Caja', 14, 18);
    doc.setFontSize(10);
    doc.text(`Cirugía: ${props.reporte.id_cirugia || props.reporte.id}`, 14, 26);
    doc.text(`Paciente: ${props.reporte.paciente || '—'}`, 14, 32);
    doc.text(`Médico: ${props.reporte.medico || '—'}`, 14, 38);
    doc.text(`Lugar: ${props.reporte.lugar_cirugia || '—'} · Fecha: ${formatFecha(props.reporte.fecha_cirugia)}`, 14, 44);
    if (salidaRemitos.value.length > 0) {
      doc.text(`Remito(s): ${salidaRemitos.value.join(', ')}`, 14, 50);
    }

    let x = 14;
    let y = 58;
    const imgW = 86;
    const imgH = 68;
    for (let i = 0; i < photosWithData.length; i++) {
      if (y + imgH > 280) {
        doc.addPage();
        y = 18;
      }
      const fmt = photosWithData[i].dataUrl.includes('image/png') ? 'PNG' : 'JPEG';
      try {
        doc.addImage(photosWithData[i].dataUrl, fmt, x, y, imgW, imgH);
      } catch {
        const imgEl = new Image();
        imgEl.src = photosWithData[i].dataUrl;
        await new Promise((res) => { imgEl.onload = res; imgEl.onerror = res; });
        const canvas = document.createElement('canvas');
        canvas.width = imgEl.naturalWidth || 800;
        canvas.height = imgEl.naturalHeight || 600;
        canvas.getContext('2d')?.drawImage(imgEl, 0, 0);
        doc.addImage(canvas.toDataURL('image/jpeg', 0.9), 'JPEG', x, y, imgW, imgH);
      }
      if (x === 14) {
        x = 110;
      } else {
        x = 14;
        y += imgH + 8;
      }
    }

    doc.save(`Salida_Caja_${props.reporte.id_cirugia || props.reporte.id}.pdf`);
  } catch (err) {
    toast.error(`No se pudo generar el PDF: ${err.message}`);
  } finally {
    isExportingPdf.value = false;
  }
};

onMounted(fetchSalidaCaja);
watch(() => props.reporte?.id, (newId, oldId) => {
  if (newId && newId !== oldId) fetchSalidaCaja();
});
</script>
