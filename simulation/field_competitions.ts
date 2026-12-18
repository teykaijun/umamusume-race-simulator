// Entry and exit rules measured from Global race replays by Aya:
// https://uma.moe/research/spot-struggle and https://uma.moe/research/dueling
// All decisions in a frame read the same positions and participant histories.
export interface CompetitionFrame {
  id: number; gate: number; rank: number; strategy: number; pos: number; lane: number;
  speed: number; hpRatio: number; finalStraight: boolean; finished: boolean;
  spotStarted: boolean; spotActive: boolean; spotExpires: number;
  duelStarted: boolean; duelActive: boolean;
}

export function spotStruggles(field: CompetitionFrame[], length: number, time: number): Set<number> {
  const next = new Set<number>();
  if (!field.some(r => r.rank === 1 && r.pos >= 150)) return next;
  const reachedCutoff = field.some(r => r.spotActive && time < r.spotExpires && r.pos >= length * 8 / 24);
  for (const style of [5, 1]) {
    const group = field.filter(r => r.strategy === style);
    if (!group.some(r => r.spotStarted)) {
      if (group.length < 2) continue;
      const leader = group.reduce((a, b) => a.rank < b.rank ? a : b);
      if (field.some(r => !r.finished && r.rank < leader.rank && (style === 5 || r.strategy !== 5))) continue;
      const near = group.filter(r => !r.finished && (r === leader || r.pos < length / 4) && leader.pos - r.pos <= 3.75 &&
        Math.abs(leader.lane - r.lane) <= .165);
      if (near.length >= 2)
        for (const r of near) next.add(r.id);
      continue;
    }
    if (reachedCutoff) continue;
    for (const r of group) {
      if (r.spotActive && !r.finished && time < r.spotExpires && group.some(other =>
        other.id !== r.id && other.spotStarted && Math.abs(other.pos - r.pos) <= 5 &&
        Math.abs(other.lane - r.lane) < .416)) next.add(r.id);
    }
  }
  return next;
}

export function spotDuration(guts: number, aptitude: number): number {
  const multiplier = [1.1, 1, .85, .75, .6, .4, .2, .1][aptitude];
  return Math.sqrt(700 * guts) * .012 * multiplier;
}

// A straight-only course never emits the final-corner transition that opens duel entry.
export function onDuelStraight(course: {corners: readonly unknown[], straights: readonly {start:number,end:number}[]}, pos: number) {
  const last = course.straights[course.straights.length - 1];
  return course.corners.length > 0 && !!last && pos >= last.start && pos < last.end;
}

export class FieldDuels {
  private contactSince = new Map<number, number>();
  private groups = new Map<number, number>();

  step(field: CompetitionFrame[], time: number): Set<number> {
    const active = new Set<number>();
    if (!field.some(r => r.finalStraight) && !this.groups.size) {
      this.contactSince.clear();
      return active;
    }
    const order = field.slice().sort((a, b) => a.gate - b.gate);
    const n = order.length;
    for (const r of order) {
      if (!r.duelActive || r.hpRatio < .05) continue;
      const group = this.groups.get(r.id);
      if (group !== undefined && order.some(other => other.id !== r.id &&
          this.groups.get(other.id) === group && Math.abs(other.pos - r.pos) <= 5)) active.add(r.id);
    }
    // Each runner chooses one eligible opponent by longest uninterrupted contact.
    // Lower gate breaks a tie. A subsequent invitation can add a third member.
    for (let i = 0; i < n; i++) {
      const r = order[i];
      let chosen: CompetitionFrame | undefined;
      let oldest = Infinity;
      for (let j = 0; j < n; j++) {
        if (j === i) continue;
        const peer = order[j];
        const pair = Math.min(i, j) * n + Math.max(i, j);
        if (i < j) {
          if ((!r.finalStraight && !peer.finalStraight) ||
              Math.abs(r.pos - peer.pos) > 3 || Math.abs(r.lane - peer.lane) > .25) this.contactSince.delete(pair);
          else if (!this.contactSince.has(pair)) this.contactSince.set(pair, time);
        }
        const since = this.contactSince.get(pair);
        if (since !== undefined && since < oldest && time - since + 1e-9 >= 2 &&
            r.hpRatio >= .15 && peer.hpRatio >= .15 && Math.min(r.rank, peer.rank) <= Math.ceil(n / 2) &&
            Math.fround(Math.abs(r.speed - peer.speed)) <= Math.fround(.6)) {
          chosen = peer;
          oldest = since;
        }
      }
      if ((!r.finalStraight && !r.finished) || this.groups.has(r.id) || !chosen) continue;
      const group = this.groups.get(chosen.id);
      if (group !== undefined && !active.has(chosen.id)) continue;
      this.groups.set(r.id, group ?? r.id);
      this.groups.set(chosen.id, group ?? r.id);
      active.add(r.id);
      active.add(chosen.id);
    }
    return active;
  }
}
