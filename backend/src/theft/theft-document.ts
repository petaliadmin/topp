import PDFDocument from 'pdfkit';

export interface DocumentPosition {
  recordedAt: Date;
  lat: number;
  lng: number;
  speedKmh: number;
}

export interface DocumentAlert {
  occurredAt: Date;
  label: string;
}

export interface TheftDocumentData {
  reportId: string;
  trackerName: string;
  trackerLabel: string;
  identifier: string;
  herd: string | null;
  ownerPhone: string | null;
  status: 'stolen' | 'found';
  since: Date;
  reportedAt: Date;
  foundAt: Date | null;
  note: string | null;
  positions: DocumentPosition[];
  alerts: DocumentAlert[];
  generatedAt: Date;
}

/** Heure du Sénégal (UTC), lisible : « 21/12/2026 à 02 h 05 ». */
export function formatDakar(date: Date): string {
  const p = (n: number) => String(n).padStart(2, '0');
  return (
    `${p(date.getUTCDate())}/${p(date.getUTCMonth() + 1)}/${date.getUTCFullYear()} ` +
    `à ${p(date.getUTCHours())} h ${p(date.getUTCMinutes())}`
  );
}

const coords = (p: { lat: number; lng: number }) => `${p.lat.toFixed(5)}, ${p.lng.toFixed(5)}`;

/** Au plus `max` points, en gardant le premier et le dernier. */
export function sample<T>(items: T[], max: number): T[] {
  if (items.length <= max) return items;
  const step = (items.length - 1) / (max - 1);
  return Array.from({ length: max }, (_, i) => items[Math.round(i * step)]!);
}

/**
 * Dossier de vol à remettre à la gendarmerie : faits, dernière position
 * sûre, trajet dessiné, alertes et relevé horodaté des positions.
 */
export function renderTheftDocument(data: TheftDocumentData): Promise<Buffer> {
  const doc = new PDFDocument({
    size: 'A4',
    margin: 48,
    info: {
      Title: `Dossier de vol – ${data.trackerName}`,
      Author: 'Topp',
      Subject: 'Relevé GPS pour dépôt de plainte',
    },
  });
  const chunks: Buffer[] = [];
  doc.on('data', (c: Buffer) => chunks.push(c));
  const done = new Promise<Buffer>((resolve) => doc.on('end', () => resolve(Buffer.concat(chunks))));

  const first = data.positions[0];
  const last = data.positions[data.positions.length - 1];
  const lastSafe = [...data.positions].reverse().find((p) => p.recordedAt <= data.since) ?? first;

  doc.fontSize(20).font('Helvetica-Bold').text('Dossier de vol de bétail');
  doc.moveDown(0.2).fontSize(10).font('Helvetica').fillColor('#555')
    .text(`Établi par Topp le ${formatDakar(data.generatedAt)} (heure du Sénégal). Référence ${data.reportId}.`);
  doc.fillColor('#000').moveDown();

  const line = (label: string, value: string) => {
    doc.font('Helvetica-Bold').fontSize(11).text(`${label} : `, { continued: true });
    doc.font('Helvetica').text(value);
  };
  doc.fontSize(14).font('Helvetica-Bold').text('Les faits');
  doc.moveDown(0.3);
  line('Suivi', `${data.trackerName} (${data.trackerLabel})`);
  if (data.herd) line('Troupeau', data.herd);
  line('Identifiant de l’appareil', data.identifier);
  if (data.ownerPhone) line('Déclarant', data.ownerPhone);
  line('En sécurité jusqu’au', formatDakar(data.since));
  line('Vol déclaré le', formatDakar(data.reportedAt));
  line(
    'Situation',
    data.status === 'found' && data.foundAt
      ? `retrouvé le ${formatDakar(data.foundAt)}`
      : 'toujours recherché',
  );
  if (data.note) line('Observations', data.note);
  doc.moveDown();

  doc.fontSize(14).font('Helvetica-Bold').text('Positions clés');
  doc.moveDown(0.3);
  if (!last) {
    doc.font('Helvetica').fontSize(11).text('Aucune position enregistrée sur la période.');
  } else {
    if (lastSafe) {
      line('Dernière position sûre', `${formatDakar(lastSafe.recordedAt)}, ${coords(lastSafe)}`);
    }
    line('Dernière position connue', `${formatDakar(last.recordedAt)}, ${coords(last)}`);
    doc.font('Helvetica').fontSize(10).fillColor('#1f5eff')
      .text(`https://www.openstreetmap.org/?mlat=${last.lat}&mlon=${last.lng}#map=15/${last.lat}/${last.lng}`, {
        link: `https://www.openstreetmap.org/?mlat=${last.lat}&mlon=${last.lng}#map=15/${last.lat}/${last.lng}`,
      });
    doc.fillColor('#000');
  }
  doc.moveDown();

  if (data.positions.length >= 2) drawTrack(doc, data.positions, data.since);

  if (data.alerts.length > 0) {
    doc.fontSize(14).font('Helvetica-Bold').text('Alertes reçues');
    doc.moveDown(0.3).font('Helvetica').fontSize(10);
    for (const a of data.alerts) doc.text(`• ${formatDakar(a.occurredAt)} : ${a.label}`);
    doc.moveDown();
  }

  doc.addPage();
  doc.fontSize(14).font('Helvetica-Bold').text('Relevé des positions');
  doc.moveDown(0.3).font('Helvetica').fontSize(9).fillColor('#555')
    .text('Heure du Sénégal ; latitude, longitude en degrés (WGS 84) ; vitesse en km/h.');
  doc.fillColor('#000').moveDown(0.5).font('Courier').fontSize(8.5);
  for (const p of sample(data.positions, 400)) {
    doc.text(`${formatDakar(p.recordedAt)}   ${coords(p)}   ${Math.round(p.speedKmh)} km/h`);
  }
  doc.moveDown().font('Helvetica').fontSize(8.5).fillColor('#555').text(
    'Positions fournies par l’appareil GPS ou le téléphone suivi, horodatées par l’appareil ' +
      'et conservées par Topp. Ce document ne remplace pas les constatations des enquêteurs.',
  );

  doc.end();
  return done;
}

/** Trajet dessiné à l'échelle, sans fond de carte : avant le vol en gris, après en rouge. */
function drawTrack(doc: PDFKit.PDFDocument, positions: DocumentPosition[], since: Date): void {
  const width = doc.page.width - 96;
  const height = 220;
  const top = doc.y;
  const lats = positions.map((p) => p.lat);
  const lngs = positions.map((p) => p.lng);
  const minLat = Math.min(...lats);
  const maxLat = Math.max(...lats);
  const minLng = Math.min(...lngs);
  const maxLng = Math.max(...lngs);
  const cos = Math.cos(((minLat + maxLat) / 2) * (Math.PI / 180));
  const spanX = Math.max((maxLng - minLng) * cos, 1e-4);
  const spanY = Math.max(maxLat - minLat, 1e-4);
  const scale = Math.min((width - 20) / spanX, (height - 20) / spanY);
  // Trajet centré dans le cadre.
  const left = 48 + (width - spanX * scale) / 2;
  const bottom = top + height - (height - spanY * scale) / 2;
  const x = (p: DocumentPosition) => left + (p.lng - minLng) * cos * scale;
  const y = (p: DocumentPosition) => bottom - (p.lat - minLat) * scale;

  doc.rect(48, top, width, height).lineWidth(0.5).strokeColor('#bbb').stroke();
  const points = sample(positions, 600);
  for (let i = 1; i < points.length; i++) {
    const a = points[i - 1]!;
    const b = points[i]!;
    doc.moveTo(x(a), y(a)).lineTo(x(b), y(b)).lineWidth(1.5)
      .strokeColor(b.recordedAt > since ? '#d32f2f' : '#888').stroke();
  }
  const end = points[points.length - 1]!;
  doc.circle(x(points[0]!), y(points[0]!), 3).fillColor('#888').fill();
  doc.circle(x(end), y(end), 4).fillColor('#d32f2f').fill();

  const kmWide = (spanX * 111.32).toFixed(1).replace('.', ',');
  doc.fillColor('#555').font('Helvetica').fontSize(8.5)
    .text(`Gris : avant le vol. Rouge : après. Largeur du cadre : environ ${kmWide} km. Nord en haut.`, 48, top + height + 4);
  doc.fillColor('#000');
  doc.x = 48;
  doc.moveDown();
}
