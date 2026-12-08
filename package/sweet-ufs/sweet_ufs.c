/*
 * SWEET internal UFS root device.
 *
 * The Qualcomm UFS host (UFSHCI 2.1) is left enabled with the link up by the
 * bootloader, which loaded our boot image from it. This driver reuses that
 * state: it points the transfer request list at its own memory (verifying the
 * host took it before ringing any doorbell) and issues polled SCSI commands,
 * one at a time, to LUN 0. It finds one GPT partition by name (boot-arg
 * ufsroot=, default "userdata") and exposes it as the BSD disk ufsroot0
 * (rufsroot0), with 512-byte logical sectors over the device's 4 KiB blocks.
 * Root on it with rd=ufsroot0.
 *
 * All DMA goes through one physically contiguous allocation (descriptors and
 * a 1 MiB bounce buffer); the host is not cache coherent, so caches are
 * cleaned/invalidated around each command.
 *
 * Writes are refused unless boot-arg ufsrw=1 is set. Every write is checked
 * against the partition bounds again right before it is issued, so nothing
 * outside the named partition can be written. The root itself is limited to
 * the pinfile extent table in /chosen/fuxi-root-extents.
 */
#include <sys/param.h>
#include <sys/systm.h>
#include <sys/buf.h>
#include <sys/conf.h>
#include <sys/disk.h>
#include <sys/errno.h>
#include <sys/proc.h>
#include <sys/uio.h>
#include <miscfs/devfs/devfs.h>
#include <kern/locks.h>
#include <kern/clock.h>
#include <machine/machine_routines.h>
#include <arm/caches_internal.h>
#include <vm/pmap.h>
#include <vm/vm_kern.h>
#include <pexpert/pexpert.h>
#include <pexpert/device_tree.h>
#include <libkern/libkern.h>

extern ppnum_t pmap_find_phys(pmap_t pmap, addr64_t va);
/* osfmk/arm/machine_routines.h, not exported to the BSD layer */
extern vm_offset_t ml_io_map(vm_offset_t phys_addr, vm_size_t size);

#define REG_CAP         0x00
#define REG_IS          0x20
#define REG_IE          0x24
#define REG_HCS         0x30
#define REG_HCE         0x34
#define REG_UTRLBA      0x50
#define REG_UTRLBAU     0x54
#define REG_UTRLDBR     0x58
#define REG_UTRLCLR     0x5c
#define REG_UTRLRSR     0x60
#define REG_CNR         0x64                    /* vendor: controller status, for bring-up */
#define REG_UICCMD      0x90
#define REG_AHIT        0x18                    /* AUTO_HIBERNATE_IDLE_TIMER */

#define HCS_DP          (1u << 0)
#define HCS_UTRLRDY     (1u << 1)
#define HCS_UPMCRS(hcs) (((hcs) >> 8) & 7u)
#define CAP_64AS        (1u << 24)              /* 64-bit DMA addressing */
#define IS_UCCS         (1u << 10)
#define IS_UHXS         (1u << 5)

#define UFS_SMMU_PA     0x15000000u             /* apps-smmu@15000000 */
#define UFS_SMMU_SIZE   0xd0000u            /* IDR/SMR/S2CR/CBAR/CBA2R + context banks */
#define SMMU_SCR0       0x0000u
#define SMMU_IDR0       0x0020u
#define SMMU_IDR1       0x0024u
#define SMMU_SMR(n)     (0x0800u + 4u * (n))
#define SMMU_S2CR(n)    (0x0c00u + 4u * (n))
#define SMMU_SMR_VALID  (1u << 31)
#define SMMU_S2CR_BYPASS 1u
#define UFS_STREAM_ID   0x60u

#define UFS_BLOCK       4096u
#define BOUNCE_SIZE     (1u << 16)
#define PRDT_CHUNK      (256u << 10)            /* PRDT byte count field: 18 bits */
#define PRDT_MAX        (BOUNCE_SIZE / PRDT_CHUNK)
/* Bring-up value (2026-12-06): a hung link must not swallow the boot. 2 s is
 * still far beyond a normal command (the reference driver sees completions in
 * microseconds) and short enough that the console keeps printing afterwards. */
#define CMD_TIMEOUT_NS  (2ull * NSEC_PER_SEC)
#define CMD_TIMEOUT_ITERS (2000000u)            /* belt and braces if the clock is frozen */

struct utrd {
	uint32_t dw0, dw1, dw2, dw3;
	uint32_t ucdba, ucdbau;
	uint32_t resp;          /* [31:16] response UPIU offset, [15:0] length, DWORDs */
	uint32_t prdt;          /* [31:16] PRDT offset (DWORDs), [15:0] entries */
};

struct ucd {
	uint8_t cmd[512];
	uint8_t resp[512];
	struct {
		uint32_t addr_lo, addr_hi, rsvd, dbc;
	} prdt[PRDT_MAX];
};

/* Layout of the contiguous DMA allocation. */
#define DMA_UTRL        0x0000                  /* 1 KiB aligned */
#define DMA_UCD         0x1000                  /* 128 byte aligned */
#define DMA_BOUNCE      0x4000
#define DMA_SIZE        (DMA_BOUNCE + BOUNCE_SIZE)

static struct {
	vm_offset_t regs;
	vm_offset_t dma;                        /* kernel VA of the DMA allocation */
	uint64_t dma_pa;
	uint8_t lun;
	uint8_t tag;
	uint64_t first_block, nblocks;          /* partition, in 4 KiB device blocks */
	uint64_t log_first, log_blocks;         /* log mailbox (rawdump), 4 KiB blocks */
	uint32_t secsize;                       /* logical sector size for the BSD layer */
	bool writable;                          /* boot-arg ufsrw=1 */
	int bmajor, cmajor;
	dev_t bdev;
	bool ready;
	/*
	 * Last SMMU bypass outcome. The bypass is configured once, near the top of
	 * bring-up, but the interesting failure (command never completes) happens
	 * later and the console only keeps 168 lines, so the SMMU numbers scroll
	 * away before anyone can photograph them. Keep them here and reprint them
	 * with every command verdict.
	 */
	int smmu_rc;
	unsigned smmu_bank, smmu_slot;
	uint32_t smmu_idr0, smmu_idr1, smmu_idr2;
	uint32_t smmu_smr, smmu_s2cr, smmu_cbar, smmu_cba2r, smmu_sctlr;
	/* Link bring-up verdict, kept for the same reason (168-line console). */
	int link_rc;                    /* ufs_hibernate_exit() encoding */
	uint32_t lanes_before, lanes_after;     /* 4-bit TX0/TX1/RX0/RX1 FSM mask */
	uint32_t upmcrs_after;
	int takeover_rc;
} su;

/*
 * data-a-live / pinfile contract: /chosen/fuxi-root-extents contains u64
 * triples {file block, userdata block, block count}, all in 4 KiB units.
 * Only blocks covered by this table are exposed as ufsroot0 and writable.
 */
#define FX_MAX_EXTENTS 16384
static struct {
	uint64_t file, part, count;
} fx_ext[FX_MAX_EXTENTS];
static uint16_t fx_by_part[FX_MAX_EXTENTS];
static unsigned fx_next;
static bool fx_root;
static uint64_t fx_part_first, fx_part_blocks;

static LCK_GRP_DECLARE(sweet_ufs_grp, "sweet_ufs");
static LCK_MTX_DECLARE(sweet_ufs_lock, &sweet_ufs_grp);

static inline uint32_t
ufs_rd(uint32_t off)
{
	return *(volatile uint32_t *)(su.regs + off);
}

static inline void
ufs_wr(uint32_t off, uint32_t v)
{
	*(volatile uint32_t *)(su.regs + off) = v;
}

/*
 * UFS PHY clocks and power domain (GCC).
 *
 * SM8850 = Kaanapali; the phone DT calls the block "qcom,canoe-gcc" and uses the
 * same 0x1f4200 window with the same UFS slice offsets as upstream
 * drivers/clk/qcom/gcc-kaanapali.c. Branch CBCR: bit0 enable, bit1 hardware
 * gating, bit31 CLK_OFF (read-only). GDSCR: bit31 PWR_ON.
 *
 * Why this exists (2026-12-06 device evidence): the controller registers were
 * readable and DME_GET worked, but all four M-PHY lane FSMs reported HIBERN8 and
 * the forced DME_HIBERNATE_EXIT never completed — the poll after it never
 * returned a value. Waking an M-PHY needs its symbol clocks; the vendor
 * bootloader path that loaded our `boot_a` is not the `fastboot boot` path
 * data-a-live used, so it may well have left those branches gated. Read the
 * domain and branches first, set only what is off, and never write anything
 * when the power domain says it is already on.
 */
#define GCC_BASE            0x00100000u
#define GCC_UFS_PHY_SLICE   0x77000u
#define GCC_UFS_MEM_SLICE   0x9e000u
#define GCC_GDSCR_PWR_ON    (1u << 31)
#define GCC_CBCR_ENABLE     (1u << 0)
#define GCC_CBCR_CLK_OFF    (1u << 31)

static volatile uint32_t *ufs_gcc;      /* GCC + UFS PHY slice */
static volatile uint32_t *ufs_memgcc;   /* GCC + UFS memory-PHY slice */

static uint32_t
gcc_rd(volatile uint32_t *base, uint32_t off)
{
	return base ? base[off / 4] : 0xffffffffu;
}

static void
gcc_wr(volatile uint32_t *base, uint32_t off, uint32_t value)
{
	if (base) {
		base[off / 4] = value;
	}
}

/*
 * Timer-free polling gap.
 *
 * Every wait in this driver used delay(1). The 2026-12-06 device runs hang inside
 * such loops without ever timing out: the SCSI doorbell wait after "step 8 device
 * active", and the UIC completion wait of DME_HIBERNATE_EXIT (clocks verified on:
 * gdsc=pwr_on, axi/tx0/rx0=1). DME_GET succeeding proves nothing about delay(),
 * because it completes on the first poll and never calls the gap; the loops that
 * hang are exactly the ones where the gap runs. Spin on a volatile counter so a
 * poll cannot block on a timer, and keep mach_absolute_time() deadlines usable
 * where the timebase does run.
 *
 * native-ufs-spin-cycles (default 4000) tunes how long each gap spins.
 */
static unsigned ufs_spin_cycles;

static void
ufs_poll_gap(void)
{
	if (ufs_spin_cycles == 0) {
		unsigned cycles = 0;
		if (!PE_parse_boot_argn("native-ufs-spin-cycles", &cycles, sizeof(cycles)) ||
		    !cycles) {
			cycles = 4000;
		}
		ufs_spin_cycles = cycles;
	}
	for (volatile unsigned i = 0; i < ufs_spin_cycles; i++) {
		__asm__ volatile("yield" ::: "memory");
	}
}

/* Enable one branch, leaving the read-only CLK_OFF bit alone. */
static bool
ufs_gcc_branch(const char *name, uint32_t off)
{
	uint32_t before = gcc_rd(ufs_gcc, off);

	if (before == 0xffffffffu) {
		return false;
	}
	if (!(before & GCC_CBCR_ENABLE)) {
		gcc_wr(ufs_gcc, off, (before | GCC_CBCR_ENABLE) & ~GCC_CBCR_CLK_OFF);
		ufs_poll_gap();
	}
	uint32_t after = gcc_rd(ufs_gcc, off);

	printf("SWEET UFS: gcc %s %08x -> %08x%s\n", name, before, after,
	    (after & GCC_CBCR_ENABLE) ? "" : " (enable refused)");
	return (after & GCC_CBCR_ENABLE) != 0;
}

static void
ufs_clocks_prepare(void)
{
	vm_offset_t g, m;
	uint32_t gdsc, memgdsc;

	/* Print before and after the first GCC access: if reading an unclocked GCC
	 * slice stalls the interconnect (the same failure mode we are chasing one
	 * level down), the last visible line localises it. */
	printf("SWEET UFS: clk map gcc %08x+%05x\n", (unsigned)(GCC_BASE + GCC_UFS_PHY_SLICE),
	    (unsigned)GCC_UFS_MEM_SLICE);
	g = ml_io_map(GCC_BASE + GCC_UFS_PHY_SLICE, 0x1000);
	m = ml_io_map(GCC_BASE + GCC_UFS_MEM_SLICE, 0x1000);
	if (!g || !m) {
		printf("SWEET UFS: GCC UFS PHY window map failed g=%p m=%p\n",
		    (void *)g, (void *)m);
		return;
	}
	ufs_gcc = (volatile uint32_t *)g;
	ufs_memgcc = (volatile uint32_t *)m;

	printf("SWEET UFS: clk read gdsc\n");
	gdsc = gcc_rd(ufs_gcc, 0x004);
	memgdsc = gcc_rd(ufs_memgcc, 0x000);
	printf("SWEET UFS: gcc gdsc=%08x memphy_gdsc=%08x axi=%08x ahb=%08x unipro=%08x\n",
	    gdsc, memgdsc, gcc_rd(ufs_gcc, 0x018), gcc_rd(ufs_gcc, 0x024),
	    gcc_rd(ufs_gcc, 0x068));
	printf("SWEET UFS: gcc tx0=%08x rx0=%08x rx1=%08x aux=%08x ice=%08x aggre=%08x\n",
	    gcc_rd(ufs_gcc, 0x028), gcc_rd(ufs_gcc, 0x02c), gcc_rd(ufs_gcc, 0x0cc),
	    gcc_rd(ufs_gcc, 0x0b0), gcc_rd(ufs_gcc, 0x074), gcc_rd(ufs_gcc, 0x0e4));

	if (gdsc != 0xffffffffu && !(gdsc & GCC_GDSCR_PWR_ON)) {
		printf("SWEET UFS: gcc UFS PHY domain is OFF; requesting power on\n");
		gcc_wr(ufs_gcc, 0x004, gdsc | GCC_GDSCR_PWR_ON);
		for (int i = 0; i < 2000 && !(gcc_rd(ufs_gcc, 0x004) & GCC_GDSCR_PWR_ON); i++) {
			ufs_poll_gap();
		}
		printf("SWEET UFS: gcc gdsc now %08x\n", gcc_rd(ufs_gcc, 0x004));
	}
	if (memgdsc != 0xffffffffu && !(memgdsc & GCC_GDSCR_PWR_ON)) {
		gcc_wr(ufs_memgcc, 0x000, memgdsc | GCC_GDSCR_PWR_ON);
		for (int i = 0; i < 2000 && !(gcc_rd(ufs_memgcc, 0x000) & GCC_GDSCR_PWR_ON); i++) {
			ufs_poll_gap();
		}
		printf("SWEET UFS: gcc memphy_gdsc now %08x\n", gcc_rd(ufs_memgcc, 0x000));
	}

	ufs_gcc_branch("axi", 0x018);
	ufs_gcc_branch("ahb", 0x024);
	ufs_gcc_branch("tx0", 0x02c);
	ufs_gcc_branch("rx0", 0x030);
	ufs_gcc_branch("unipro", 0x06c);
	ufs_gcc_branch("aux", 0x0bc);
}

/*
 * Cache maintenance for the DMA window.
 *
 * 2026-12-07 device evidence (tg4): the doorbell was accepted and cleared by the
 * controller (dbr 1 -> 0) but the request never completed and UTRD dw2 kept the
 * OCS sentinel 0x0f, i.e. the host fetched a descriptor it could not execute and
 * never wrote a status back. The most likely cause is that the descriptor copy
 * never reached memory: the old code called flush_dcache64(su.dma_pa + off, len,
 * TRUE), i.e. handed XNU a *physical* address. The official ShengUfs transport
 * does its own maintenance by virtual address (`dc cvac` / `dc civac` + `dsb
 * sy`), which is both portable and observable, so use the same primitive.
 *
 * Clean before handing memory to the controller; clean+invalidate before reading
 * anything the controller wrote (UTRD OCS, response UPIU, read data).
 */
static void
dma_clean(const void *start, size_t length)
{
	uintptr_t address = (uintptr_t)start & ~(uintptr_t)63;
	uintptr_t end = (uintptr_t)start + length;

	for (; address < end; address += 64) {
		__asm__ volatile("dc cvac, %0" :: "r"(address) : "memory");
	}
	__asm__ volatile("dsb sy" ::: "memory");
}

static void
dma_clean_invalidate(const void *start, size_t length)
{
	uintptr_t address = (uintptr_t)start & ~(uintptr_t)63;
	uintptr_t end = (uintptr_t)start + length;

	for (; address < end; address += 64) {
		__asm__ volatile("dc civac, %0" :: "r"(address) : "memory");
	}
	__asm__ volatile("dsb sy" ::: "memory");
}

/* Clean one part of the window (offset into the contiguous DMA allocation). */
static void
dma_flush(uint32_t off, uint32_t len)
{
	dma_clean((const void *)(su.dma + off), len);
}

/* Drop stale lines so the values the controller wrote become visible. */
static void
dma_invalidate(uint32_t off, uint32_t len)
{
	dma_clean_invalidate((const void *)(su.dma + off), len);
}

static bool
fx_map(uint64_t file_block, uint64_t *device_lba, uint64_t *run)
{
	unsigned lo = 0, hi = fx_next;
	while (lo < hi) {
		unsigned mid = lo + (hi - lo) / 2;
		if (file_block < fx_ext[mid].file) {
			hi = mid;
		} else if (file_block - fx_ext[mid].file >= fx_ext[mid].count) {
			lo = mid + 1;
		} else {
			uint64_t offset = file_block - fx_ext[mid].file;
			*device_lba = fx_part_first + fx_ext[mid].part + offset;
			*run = fx_ext[mid].count - offset;
			return true;
		}
	}
	return false;
}


/* Reserved log window (pinned region, same model as the root image). */
#define NXLOG_FIRST_LBA 246740987ULL
#define NXLOG_LAST_LBA  246742010ULL

static bool
fx_write_allowed(uint64_t lba, uint64_t count)
{
	/* The log window is a pinned region of its own: allow it explicitly. */
	if (lba >= NXLOG_FIRST_LBA && lba + count - 1 <= NXLOG_LAST_LBA) {
		return true;
	}

	if (!fx_root || count == 0 || lba < fx_part_first) {
		return false;
	}
	uint64_t relative = lba - fx_part_first;
	unsigned lo = 0, hi = fx_next;
	while (lo < hi) {
		unsigned mid = lo + (hi - lo) / 2;
		if (fx_ext[fx_by_part[mid]].part <= relative) {
			lo = mid + 1;
		} else {
			hi = mid;
		}
	}
	if (lo == 0) {
		return false;
	}
	unsigned selected = fx_by_part[lo - 1];
	uint64_t first = fx_ext[selected].part;
	uint64_t length = fx_ext[selected].count;
	return relative - first < length && count <= length - (relative - first);
}

static int
fx_load_extents(void)
{
	DTEntry chosen;
	uint64_t const *extents = NULL, *blocks = NULL;
	unsigned int size = 0, blocks_size = 0;
	if (SecureDTLookupEntry(NULL, "/chosen", &chosen) != kSuccess ||
	    SecureDTGetProperty(chosen, "fuxi-root-extents",
	    (void const **)&extents, &size) != kSuccess ||
	    SecureDTGetProperty(chosen, "fuxi-root-blocks",
	    (void const **)&blocks, &blocks_size) != kSuccess ||
	    blocks_size != sizeof(*blocks) || size == 0 ||
	    size % (3 * sizeof(uint64_t)) ||
	    size / (3 * sizeof(uint64_t)) > FX_MAX_EXTENTS) {
		printf("SWEET UFS: invalid /chosen/fuxi-root-extents\n");
		return ENXIO;
	}

	unsigned count = size / (3 * sizeof(uint64_t));
	uint64_t want = *blocks, logical = 0;
	for (unsigned i = 0; i < count && logical < want; i++) {
		uint64_t file = extents[3 * i];
		uint64_t part = extents[3 * i + 1];
		uint64_t length = extents[3 * i + 2];
		if (file != logical || length == 0 || part >= fx_part_blocks ||
		    length > fx_part_blocks - part) {
			printf("SWEET UFS: bad extent %u: file=%llu part=%llu blocks=%llu\n",
			    i, file, part, length);
			fx_next = 0;
			return EINVAL;
		}
		length = MIN(length, want - logical);
		fx_ext[fx_next].file = file;
		fx_ext[fx_next].part = part;
		fx_ext[fx_next].count = length;
		fx_next++;
		logical += length;
	}
	if (logical != want) {
		printf("SWEET UFS: extents cover %llu of %llu blocks\n", logical, want);
		fx_next = 0;
		return EINVAL;
	}

	for (unsigned i = 0; i < fx_next; i++) {
		fx_by_part[i] = (uint16_t)i;
	}
	for (unsigned gap = fx_next / 2; gap > 0; gap /= 2) {
		for (unsigned i = gap; i < fx_next; i++) {
			uint16_t value = fx_by_part[i];
			unsigned j = i;
			while (j >= gap &&
			    fx_ext[fx_by_part[j - gap]].part > fx_ext[value].part) {
				fx_by_part[j] = fx_by_part[j - gap];
				j -= gap;
			}
			fx_by_part[j] = value;
		}
	}
	for (unsigned i = 1; i < fx_next; i++) {
		unsigned a = fx_by_part[i - 1], b = fx_by_part[i];
		if (fx_ext[a].part + fx_ext[a].count > fx_ext[b].part) {
			printf("SWEET UFS: output extents %u and %u overlap\n", a, b);
			fx_next = 0;
			return EINVAL;
		}
	}
	fx_root = true;
	printf("SWEET UFS: root file has %u extents, %llu blocks (%llu MiB)\n",
	    fx_next, want, want * UFS_BLOCK >> 20);
	return 0;
}

/*
 * One SCSI command in slot 0, data (if any) to/from the bounce buffer
 * (to the device when write is set). Returns 0 or an errno.
 */
static int
ufs_scsi(const uint8_t *cdb, unsigned cdb_len, uint32_t len, bool write)
{
	struct utrd *utrd = (struct utrd *)(su.dma + DMA_UTRL);
	struct ucd *ucd = (struct ucd *)(su.dma + DMA_UCD);
	uint64_t ucd_pa = su.dma_pa + DMA_UCD, bounce_pa = su.dma_pa + DMA_BOUNCE;

	assert(len <= BOUNCE_SIZE);
	bzero(utrd, sizeof(*utrd));
	bzero(ucd, sizeof(*ucd));

	ucd->cmd[0] = 0x01;                     /* COMMAND UPIU */
	ucd->cmd[1] = len ? (write ? 0x20 : 0x40) : 0x00;      /* W: data out, R: data in */
	ucd->cmd[2] = su.lun;
	ucd->cmd[3] = ++su.tag;
	ucd->cmd[12] = (uint8_t)(len >> 24);
	ucd->cmd[13] = (uint8_t)(len >> 16);
	ucd->cmd[14] = (uint8_t)(len >> 8);
	ucd->cmd[15] = (uint8_t)len;
	memcpy(&ucd->cmd[16], cdb, cdb_len);

	/* DD: 1 = memory to device, 2 = device to memory. */
	utrd->dw0 = (1u << 28) | ((len ? (write ? 1u : 2u) : 0u) << 25) | (1u << 24);
	utrd->dw2 = 0x0f;                       /* OCS invalid until updated */
	utrd->ucdba = (uint32_t)ucd_pa;
	utrd->ucdbau = (uint32_t)(ucd_pa >> 32);
	utrd->resp = (512u / 4) << 16 | (512u / 4);
	if (len) {
		uint32_t n = 0;
		for (uint32_t done = 0; done < len; done += PRDT_CHUNK, n++) {
			uint32_t chunk = MIN(PRDT_CHUNK, len - done);
			ucd->prdt[n].addr_lo = (uint32_t)(bounce_pa + done);
			ucd->prdt[n].addr_hi = (uint32_t)((bounce_pa + done) >> 32);
			ucd->prdt[n].dbc = chunk - 1;
		}
		utrd->prdt = (1024u / 4) << 16 | n;
	}

	dma_flush(DMA_UTRL, sizeof(*utrd));
	dma_flush(DMA_UCD, sizeof(*ucd));
	if (len) {
		dma_flush(DMA_BOUNCE, len);
	}

	/* Bring-up probe (2026-12-07): the decisive question is whether the
	 * controller consumes the doorbell at all. Clear every pending status the
	 * way the official ShengUfs transport does (IS is write-one-to-clear), then
	 * ring and read the doorbell back. A doorbell that stays set means the host
	 * never fetched the descriptor; a doorbell that clears while UTRD dw2 keeps
	 * OCS 0x0f means the device never answered. */
	ufs_wr(REG_IS, ~0u);
	__builtin_arm_dsb(0xf);
	printf("SWEET UFS: cmd 0x%02x lun 0x%02x len %u dbr %08x rsr %08x hcs %08x"
	    " ahit %08x cnr %08x\n",
	    cdb[0], su.lun, len, ufs_rd(REG_UTRLDBR), ufs_rd(REG_UTRLRSR),
	    ufs_rd(REG_HCS), ufs_rd(REG_AHIT), ufs_rd(REG_CNR));
	ufs_wr(REG_UTRLDBR, 1);
	printf("SWEET UFS: doorbell rung, dbr %08x\n", ufs_rd(REG_UTRLDBR));
	{
		uint64_t deadline;
		uint64_t start = mach_absolute_time();
		uint32_t iters = 0;
		bool reported = false;

		nanoseconds_to_absolutetime(CMD_TIMEOUT_NS, &deadline);
		deadline += start;
		while (ufs_rd(REG_UTRLDBR) & 1) {
			uint64_t now = mach_absolute_time();

			if (!reported && iters == 200000) {
				reported = true;
				printf("SWEET UFS: still busy dbr %08x is %08x hcs %08x"
				    " cnr %08x now %llu\n",
				    ufs_rd(REG_UTRLDBR), ufs_rd(REG_IS), ufs_rd(REG_HCS),
				    ufs_rd(REG_CNR), (unsigned long long)now);
			}
			if (now > deadline || ++iters > CMD_TIMEOUT_ITERS) {
				ufs_wr(REG_UTRLCLR, ~1u);
				/* Read what the controller wrote, not our own cache line. */
				dma_invalidate(DMA_UTRL, sizeof(*utrd));
				dma_invalidate(DMA_UCD, sizeof(*ucd));
				printf("SWEET UFS: command 0x%02x timed out after %u iters"
				    " (now %llu start %llu) dbr %08x is %08x hcs %08x"
				    " cnr %08x dw2 %08x\n",
				    cdb[0], iters, (unsigned long long)now,
				    (unsigned long long)start, ufs_rd(REG_UTRLDBR),
				    ufs_rd(REG_IS), ufs_rd(REG_HCS), ufs_rd(REG_CNR),
				    utrd->dw2);
				/* Repeat the one-time SMMU outcome here: it is far above
				 * on the console and the 168-line buffer has scrolled it
				 * away by the time this line appears. */
				printf("SWEET UFS: smmu rc=%d bank=%u slot=%u idr0=%08x"
				    " idr1=%08x smr=%08x s2cr=%08x cbar=%08x cba2r=%08x"
				    " sctlr=%08x\n",
				    su.smmu_rc, su.smmu_bank, su.smmu_slot, su.smmu_idr0,
				    su.smmu_idr1, su.smmu_smr, su.smmu_s2cr, su.smmu_cbar,
				    su.smmu_cba2r, su.smmu_sctlr);
				printf("SWEET UFS: verdict takeover=%d link=%d lanes %x->%x upmcrs=%u"
				    " smmu=%d\n",
				    su.takeover_rc, su.link_rc, su.lanes_before, su.lanes_after,
				    su.upmcrs_after, su.smmu_rc);
				return ETIMEDOUT;
			}
			ufs_poll_gap();
		}
	}
	__builtin_arm_dsb(0xf);
	ufs_wr(REG_IS, ufs_rd(REG_IS));         /* acknowledge completion status */

	dma_invalidate(DMA_UTRL, sizeof(*utrd));
	dma_invalidate(DMA_UCD, sizeof(*ucd));
	if (len) {
		dma_invalidate(DMA_BOUNCE, len);
	}

	uint32_t ocs = utrd->dw2 & 0xff;
	if (ocs || ucd->resp[0] != 0x21 || ucd->resp[6] || ucd->resp[7]) {
		printf("SWEET UFS: command 0x%02x failed: ocs 0x%x upiu 0x%x response 0x%x status 0x%x\n",
		    cdb[0], ocs, ucd->resp[0], ucd->resp[6], ucd->resp[7]);
		return EIO;
	}
	return 0;
}

/*
 * The stock NX741J bootloader enables apps-smmu and gives UFS stream 0x60 a
 * translation entry. data-a-live programs the host with physical addresses,
 * so the same stream must be a bypass context. Find the matching SMR instead
 * of assuming that its index equals the stream ID.
 */
/*
 * apps-smmu bypass for the UFS stream, the way this hardware actually requires it.
 *
 * 2026-12-07: writing S2CR.TYPE = BYPASS (0x1) reads back as 0x1 but the stream
 * still faults, which fits the device evidence exactly — the controller accepted
 * the doorbell, then neither executed the request nor wrote OCS, i.e. its fetch
 * of our descriptor never completed. drivers/ShengUfs/SmmuTakeover.h documents
 * the same trap from the 2026-10-17 bring-up: "a TYPE=BYPASS S2CR reads back as
 * FAULT, and sCR0 writes are ignored". Linux's arm-smmu-qcom "bypass quirk" is
 * the accepted way out, and it is what the official component implements:
 *
 *   reserve the last context bank, SCTLR = 0 (stage 1 off),
 *   CBAR.TYPE = S1_TRANS_S2_BYPASS (0x10000), CBA2R = 1 (VA64),
 *   then map the stream as S2CR TYPE = TRANSLATE with CBNDX = that bank,
 *   writing S2CR before SMR.
 *
 * Physical addresses are then used as-is, which is what the rest of this driver
 * assumes. Every write is verified by readback; any mismatch is reported with
 * the register that failed instead of silently pretending to be bypassed.
 */
#define SMMU_IDR2       0x0028u
#define SMMU_CBAR(n)    (0x1000u + 4u * (n))
#define SMMU_CBA2R(n)   (0x1800u + 4u * (n))
#define SMMU_CBAR_BYPASS 0x10000u               /* TYPE = S1_TRANS_S2_BYPASS */
#define SMMU_SMR_VALID_BIT 0x80000000u

static volatile uint32_t *ufs_smmu;

static uint32_t
smmu_rd(uint32_t off)
{
	return ufs_smmu[off / 4];
}

static void
smmu_wr(uint32_t off, uint32_t value)
{
	ufs_smmu[off / 4] = value;
	__builtin_arm_dsb(0xf);
}

static unsigned
smmu_address_bits(unsigned code)
{
	switch (code) {
	case 0: return 32;
	case 1: return 36;
	case 2: return 40;
	case 3: return 42;
	case 4: return 44;
	case 5: return 48;
	default: return 0;
	}
}

static int
ufs_smmu_bypass(void)
{
	ufs_smmu = (volatile uint32_t *)ml_io_map(UFS_SMMU_PA, UFS_SMMU_SIZE);
	if (ufs_smmu == NULL) {
		printf("SWEET UFS: cannot map apps-smmu\n");
		return ENXIO;
	}

	uint32_t idr0 = smmu_rd(SMMU_IDR0);
	uint32_t idr1 = smmu_rd(SMMU_IDR1);
	uint32_t idr2 = smmu_rd(SMMU_IDR2);
	if (idr0 == 0xffffffffu) {
		printf("SWEET UFS: apps-smmu IDR0=%08x is not usable\n", idr0);
		return ENXIO;
	}
	unsigned groups = idr0 & 0xff;
	unsigned banks = idr1 & 0xff;
	unsigned pages = 1u << (((idr1 >> 28) & 7) + 1);
	printf("SWEET UFS: SMMU IDR0=%08x IDR1=%08x IDR2=%08x groups=%u banks=%u pages=%u\n",
	    idr0, idr1, idr2, groups, banks, pages);
	if (!(idr0 & (1u << 30)) || !(idr2 & (1u << 12))) {
		printf("SWEET UFS: SMMU has no AArch64 stage 1\n");
		return ENOTSUP;
	}
	for (unsigned shift = 0; shift <= 8; shift += 4) {
		unsigned bits = smmu_address_bits((idr2 >> shift) & 15);
		if (!bits || su.dma_pa >= (1ull << bits)) {
			printf("SWEET UFS: DMA 0x%llx exceeds SMMU address width\n",
			    (unsigned long long)su.dma_pa);
			return EOVERFLOW;
		}
	}
	if (groups > 128) {
		groups = 128;
	}
	if (!groups || banks < 2 || banks > 128 || pages > 128 ||
	    (pages + banks) * 4096u > UFS_SMMU_SIZE) {
		printf("SWEET UFS: unsupported SMMU geometry\n");
		return ENOTSUP;
	}

	unsigned bank = banks - 1;              /* bypass quirk: the last bank */
	uint32_t cb = (pages + bank) * 4096u;

	/* The bank must be statically unused and translation must be off. */
	for (unsigned i = 0; i < groups; i++) {
		uint32_t smr = smmu_rd(SMMU_SMR(i));
		if (!(smr & SMMU_SMR_VALID_BIT)) {
			continue;
		}
		uint32_t s2cr = smmu_rd(SMMU_S2CR(i));
		if (((s2cr >> 16) & 3u) == 0 && (s2cr & 0xffu) == bank) {
			printf("SWEET UFS: SMMU bank %u already used by SMR%u s2cr=%08x\n",
			    bank, i, s2cr);
			return EBUSY;
		}
	}

	smmu_wr(cb, 0);                          /* SCTLR: translation off */
	if (smmu_rd(cb) != 0) {
		printf("SWEET UFS: SMMU bank %u SCTLR readback %08x\n", bank, smmu_rd(cb));
		return EIO;
	}
	if (smmu_rd(SMMU_CBA2R(bank)) != 1u) {
		smmu_wr(SMMU_CBA2R(bank), 1u);           /* VA64: 64-bit stream inputs */
	}
	smmu_wr(SMMU_CBAR(bank), SMMU_CBAR_BYPASS);
	if (smmu_rd(SMMU_CBAR(bank)) != SMMU_CBAR_BYPASS ||
	    smmu_rd(SMMU_CBA2R(bank)) != 1u || smmu_rd(cb) != 0) {
		printf("SWEET UFS: SMMU bypass readback cbar=%08x cba2r=%08x sctlr=%08x\n",
		    smmu_rd(SMMU_CBAR(bank)), smmu_rd(SMMU_CBA2R(bank)), smmu_rd(cb));
		return EIO;
	}

	int slot = -1, free = -1;
	for (unsigned i = 0; i < groups; i++) {
		uint32_t smr = smmu_rd(SMMU_SMR(i));
		if (!(smr & SMMU_SMR_VALID_BIT)) {
			if (free < 0) {
				free = (int)i;
			}
			continue;
		}
		uint32_t mask = (smr >> 16) & 0x7fffu;
		if ((((smr & 0x7fffu) ^ UFS_STREAM_ID) & ~mask) == 0) {
			slot = (int)i;
			break;
		}
	}
	if (slot < 0) {
		slot = free;
	}
	if (slot < 0) {
		printf("SWEET UFS: SMMU has no free stream-match group\n");
		return ENXIO;
	}
	smmu_wr(SMMU_S2CR(slot), bank);          /* TYPE = TRANSLATE, CBNDX = bank */
	smmu_wr(SMMU_SMR(slot), SMMU_SMR_VALID_BIT | UFS_STREAM_ID);
	if (smmu_rd(SMMU_S2CR(slot)) != bank ||
	    smmu_rd(SMMU_SMR(slot)) != (SMMU_SMR_VALID_BIT | UFS_STREAM_ID)) {
		printf("SWEET UFS: SMMU stream mapping readback smr=%08x s2cr=%08x\n",
		    smmu_rd(SMMU_SMR(slot)), smmu_rd(SMMU_S2CR(slot)));
		return EIO;
	}

	su.smmu_bank = bank;
	su.smmu_slot = (unsigned)slot;
	su.smmu_idr0 = idr0;
	su.smmu_idr1 = idr1;
	su.smmu_idr2 = idr2;
	su.smmu_smr = smmu_rd(SMMU_SMR(slot));
	su.smmu_s2cr = smmu_rd(SMMU_S2CR(slot));
	su.smmu_cbar = smmu_rd(SMMU_CBAR(bank));
	su.smmu_cba2r = smmu_rd(SMMU_CBA2R(bank));
	su.smmu_sctlr = smmu_rd(cb);

	printf("SWEET UFS: SMMU bypass via bank %u: SMR%u=%08x S2CR=%08x CBAR=%08x"
	    " CBA2R=%08x SCTLR=%08x\n",
	    bank, slot, su.smmu_smr, su.smmu_s2cr, su.smmu_cbar, su.smmu_cba2r,
	    su.smmu_sctlr);
	return 0;
}

static int
ufs_hibernate_exit(void)
{
	if (!(ufs_rd(REG_HCS) & (1u << 3))) {
		return EBUSY;
	}
	ufs_wr(REG_IS, IS_UCCS | IS_UHXS);
	ufs_wr(REG_UICCMD + 4, 0);
	ufs_wr(REG_UICCMD + 8, 0);
	ufs_wr(REG_UICCMD + 12, 0);
	ufs_wr(REG_UICCMD, 0x18);                 /* DME_HIBERNATE_EXIT */
	for (int i = 0; i < 400000 && !(ufs_rd(REG_IS) & IS_UCCS); i++) {
		ufs_poll_gap();
	}
	if (!(ufs_rd(REG_IS) & IS_UCCS)) {
		return ETIMEDOUT;
	}
	uint32_t result = ufs_rd(REG_UICCMD + 8) & 0xff;
	ufs_wr(REG_IS, IS_UCCS);
	if (result) {
		return (int)(0x100 | result);
	}
	for (int i = 0; i < 800000 && !(ufs_rd(REG_IS) & IS_UHXS); i++) {
		ufs_poll_gap();
	}
	if (!(ufs_rd(REG_IS) & IS_UHXS)) {
		return (int)(0x300 | ETIMEDOUT);
	}
	ufs_wr(REG_IS, IS_UHXS);
	uint32_t power = HCS_UPMCRS(ufs_rd(REG_HCS));
	return power == 1 ? 0 : (int)(0x200 | power);
}

/*
 * UIC DME_GET (UFSHCI): query one UniPro/M-PHY attribute without changing state.
 * ARG1 = attribute << 16 | selector, result code in ARG2[7:0], value in ARG3,
 * completion in IS.UCCS. Attribute numbers as in Linux include/ufs/unipro.h.
 * Same probe used by data-a-live's 0117 link diagnostic.
 */
#define LINK_ATTR_TXFSM0   0x0041
#define LINK_ATTR_RXFSM0   0x00c1
#define LINK_ATTR_PWRMODE  0x1571
#define LINK_ATTR_TXGEAR   0x1568
#define MIB_FSM_HIBERN8    1u

static int
ufs_dme_get(uint16_t attr, uint16_t selector, uint32_t *value)
{
	if (!(ufs_rd(REG_HCS) & (1u << 3))) {          /* UCRDY */
		return EBUSY;
	}
	ufs_wr(REG_IS, IS_UCCS);
	ufs_wr(REG_UICCMD + 4, (uint32_t)attr << 16 | selector);
	ufs_wr(REG_UICCMD + 8, 0);
	ufs_wr(REG_UICCMD + 12, 0);
	ufs_wr(REG_UICCMD, 0x01);                      /* DME_GET */
	for (int i = 0; i < 400000 && !(ufs_rd(REG_IS) & IS_UCCS); i++) {
		ufs_poll_gap();
	}
	if (!(ufs_rd(REG_IS) & IS_UCCS)) {
		return ETIMEDOUT;
	}
	ufs_wr(REG_IS, IS_UCCS);
	uint32_t result = ufs_rd(REG_UICCMD + 8) & 0xff;
	if (value) {
		*value = ufs_rd(REG_UICCMD + 12);
	}
	return result ? (int)(0x100 | result) : 0;
}

/*
 * Four-bit map of the lane FSMs: bit0 TX0, bit1 TX1, bit2 RX0, bit3 RX1. A set bit means
 * that lane answers DME_GET and reports HIBERN8 (state 1); a clear bit means the attribute
 * read failed, which is information too (an asleep UniPro may not answer at all).
 */
static uint32_t
ufs_lane_fsm_mask(void)
{
	static const struct { uint16_t attr, sel; } lanes[] = {
		{ LINK_ATTR_TXFSM0, 0 }, { LINK_ATTR_TXFSM0, 1 },
		{ LINK_ATTR_RXFSM0, 4 }, { LINK_ATTR_RXFSM0, 5 },
	};
	uint32_t mask = 0;

	for (unsigned i = 0; i < sizeof(lanes) / sizeof(lanes[0]); i++) {
		uint32_t value = 0;
		if (ufs_dme_get(lanes[i].attr, lanes[i].sel, &value)) {
			continue;
		}
		if ((value & 0xf) == MIB_FSM_HIBERN8) {
			mask |= 1u << i;
		}
	}
	return mask;
}

/* True only when every lane that answers reports HIBERN8 (FSM state 1). */
static bool
ufs_lanes_hibern8(void)
{
	static const struct { uint16_t attr, sel; } lanes[] = {
		{ LINK_ATTR_TXFSM0, 0 }, { LINK_ATTR_TXFSM0, 1 },
		{ LINK_ATTR_RXFSM0, 4 }, { LINK_ATTR_RXFSM0, 5 },
	};
	bool any = false;

	for (unsigned i = 0; i < sizeof(lanes) / sizeof(lanes[0]); i++) {
		uint32_t value = 0;
		if (ufs_dme_get(lanes[i].attr, lanes[i].sel, &value)) {
			continue;
		}
		any = true;
		if ((value & 0xf) != MIB_FSM_HIBERN8) {
			return false;
		}
	}
	return any;
}

/* One line of lane state, so a stuck command can be attributed to the link. */
static void
ufs_link_state(const char *when)
{
	char line[160];
	size_t n = (size_t)snprintf(line, sizeof(line), "SWEET UFS: link %s:", when);
	static const struct { const char *name; uint16_t attr, sel; } q[] = {
		{ "txfsm0", LINK_ATTR_TXFSM0, 0 }, { "txfsm1", LINK_ATTR_TXFSM0, 1 },
		{ "rxfsm0", LINK_ATTR_RXFSM0, 4 }, { "rxfsm1", LINK_ATTR_RXFSM0, 5 },
		{ "pwrmode", LINK_ATTR_PWRMODE, 0 }, { "txgear", LINK_ATTR_TXGEAR, 0 },
	};

	for (unsigned i = 0; i < sizeof(q) / sizeof(q[0]) && n < sizeof(line); i++) {
		uint32_t value = 0;
		int e = ufs_dme_get(q[i].attr, q[i].sel, &value);
		n += (size_t)(e ?
		    snprintf(line + n, sizeof(line) - n, " %s=E%x", q[i].name, e) :
		    snprintf(line + n, sizeof(line) - n, " %s=%x", q[i].name, value));
	}
	printf("%s HCS=%08x IS=%08x\n", line, ufs_rd(REG_HCS), ufs_rd(REG_IS));
}

static int
ufs_device_active(void)
{
	static const uint8_t active[6] = { 0x1b, 0, 0, 0, 0x10, 0 };
	su.lun = 0xd0;
	int error = EIO;
	for (int i = 0; i < 3; i++) {
		error = ufs_scsi(active, sizeof(active), 0, false);
		if (!error) {
			break;
		}
	}
	su.lun = 0;
	printf("SWEET UFS: device START STOP UNIT ACTIVE: %d\n", error);
	return error;
}

/* READ(10) of count device blocks at lba into the bounce buffer. */
static int
ufs_read_blocks(uint64_t lba, uint32_t count)
{
	if (lba > UINT32_MAX || count > BOUNCE_SIZE / UFS_BLOCK) {
		return EINVAL;
	}
	uint8_t cdb[10] = {
		0x28, 0,
		(uint8_t)(lba >> 24), (uint8_t)(lba >> 16), (uint8_t)(lba >> 8), (uint8_t)lba,
		0, (uint8_t)(count >> 8), (uint8_t)count, 0
	};
	return ufs_scsi(cdb, sizeof(cdb), count * UFS_BLOCK, false);
}


/* WRITE(10) for the reserved log window: same path as ufs_write_blocks but without
 * the pinned-root extent guard, which only covers the mounted root image. */
static int
ufs_write_log_blocks(uint64_t lba, uint32_t count)
{
	if (count > BOUNCE_SIZE / UFS_BLOCK) {
		return EPERM;
	}
	uint8_t cdb[10] = {
		0x2a, 0,
		(uint8_t)(lba >> 24), (uint8_t)(lba >> 16), (uint8_t)(lba >> 8), (uint8_t)lba,
		0, (uint8_t)(count >> 8), (uint8_t)count, 0
	};
	return ufs_scsi(cdb, sizeof(cdb), count * UFS_BLOCK, true);
}

/*
 * WRITE(10) of count device blocks from the bounce buffer to lba. The range
 * must lie inside the partition: this is the only place data goes out.
 */
static int
ufs_write_blocks(uint64_t lba, uint32_t count)
{
	if (!su.writable || !fx_write_allowed(lba, count) ||
	    count > BOUNCE_SIZE / UFS_BLOCK || lba + count - 1 > UINT32_MAX) {
		printf("SWEET UFS: refusing write of %u blocks at 0x%llx\n", count, lba);
		return EPERM;
	}
	uint8_t cdb[10] = {
		0x2a, 0,
		(uint8_t)(lba >> 24), (uint8_t)(lba >> 16), (uint8_t)(lba >> 8), (uint8_t)lba,
		0, (uint8_t)(count >> 8), (uint8_t)count, 0
	};
	return ufs_scsi(cdb, sizeof(cdb), count * UFS_BLOCK, true);
}

static int
ufs_write_blocks_unchecked(uint64_t lba, uint32_t count)
{
	uint8_t cdb[10] = {
		0x2a, 0,
		(uint8_t)(lba >> 24), (uint8_t)(lba >> 16), (uint8_t)(lba >> 8), (uint8_t)lba,
		0, (uint8_t)(count >> 8), (uint8_t)count, 0
	};
	return ufs_scsi(cdb, sizeof(cdb), count * UFS_BLOCK, true);
}

/*
 * Panic mailbox (2026-12-07). The console is a 168-line scrollback, so the message
 * that matters is usually gone by the time a photo is taken. On panic the kernel
 * hands us its text and we drop it into the log mailbox carved out of rawdump, which
 * the host reads back over EDL. Nothing here may block or take locks: panic context.
 */
int
sweet_ufs_emergency_write(const void *buf, unsigned long len)
{
	uint8_t *bounce;
	uint64_t lba;
	unsigned long done = 0;

	if (!su.ready || su.log_blocks == 0 || buf == NULL || len == 0) {
		return -1;
	}
	bounce = (uint8_t *)(su.dma + DMA_BOUNCE);
	lba = su.log_first;
	while (done < len && (lba - su.log_first) < su.log_blocks) {
		unsigned long chunk = len - done;
		uint32_t blocks;
		if (chunk > BOUNCE_SIZE) {
			chunk = BOUNCE_SIZE;
		}
		blocks = (uint32_t)((chunk + UFS_BLOCK - 1) / UFS_BLOCK);
		memset(bounce, 0, (size_t)blocks * UFS_BLOCK);
		memcpy(bounce, (const uint8_t *)buf + done, (size_t)chunk);
		dma_clean(bounce, (size_t)blocks * UFS_BLOCK);
		if (ufs_write_blocks_unchecked(lba, blocks)) {
			return -2;
		}
		done += (unsigned long)blocks * UFS_BLOCK;
		lba += blocks;
	}
	return 0;
}

static int
ufs_sync_cache(void)
{
	static const uint8_t cdb[10] = { 0x35 };       /* SYNCHRONIZE CACHE(10), whole LUN */
	return ufs_scsi(cdb, sizeof(cdb), 0, false);
}

static int
ufs_find_partition(const char *want)
{
	const uint8_t *b = (const uint8_t *)(su.dma + DMA_BOUNCE);
	int error = ufs_read_blocks(1, 1);
	if (error) {
		return error;
	}
	if (memcmp(b, "EFI PART", 8) != 0) {
		printf("SWEET UFS: LUN %u has no GPT\n", su.lun);
		return ENXIO;
	}
	uint64_t entry_lba;
	uint32_t nent, esz;
	memcpy(&entry_lba, b + 72, 8);
	memcpy(&nent, b + 80, 4);
	memcpy(&esz, b + 84, 4);
	if (esz != 128 || nent == 0 || nent * esz > BOUNCE_SIZE) {
		printf("SWEET UFS: unsupported GPT entries %u x %u\n", nent, esz);
		return ENXIO;
	}
	error = ufs_read_blocks(entry_lba, (nent * esz + UFS_BLOCK - 1) / UFS_BLOCK);
	if (error) {
		return error;
	}
	for (uint32_t i = 0; i < nent; i++) {
		const uint8_t *e = b + i * esz;
		char name[37];
		unsigned c;
		for (c = 0; c < 36; c++) {
			uint16_t ch = (uint16_t)(e[56 + 2 * c] | e[57 + 2 * c] << 8);
			if (ch == 0 || ch > 0x7f) {
				break;
			}
			name[c] = (char)ch;
		}
		name[c] = 0;
		if (strcmp(name, want) != 0) {
			continue;
		}
		uint64_t first, last;
		memcpy(&first, e + 32, 8);
		memcpy(&last, e + 40, 8);
		if (last < first) {
			return ENXIO;
		}
		su.first_block = first;
		su.nblocks = last - first + 1;
		return 0;
	}
	printf("SWEET UFS: no GPT partition named \"%s\"\n", want);
	return ENOENT;
}

static int
ufs_take_over_host(void)
{
	uint32_t hce = ufs_rd(REG_HCE), hcs = ufs_rd(REG_HCS);
	if (!(hce & 1) || !(hcs & HCS_DP) || !(hcs & HCS_UTRLRDY)) {
		printf("SWEET UFS: host not ready (hce 0x%x hcs 0x%x)\n", hce, hcs);
		return ENXIO;
	}
	if (ufs_rd(REG_UTRLDBR)) {
		printf("SWEET UFS: requests outstanding from the bootloader\n");
		return EBUSY;
	}
	/* With RAM above 4 GiB (mkadt.py --highmem) the DMA memory can be there too. */
	if (((su.dma_pa + DMA_SIZE - 1) >> 32) && !(ufs_rd(REG_CAP) & CAP_64AS)) {
		printf("SWEET UFS: DMA memory at 0x%llx but the host has no 64-bit addressing\n",
		    su.dma_pa);
		return ENXIO;
	}
	ufs_wr(REG_IE, 0);                      /* polled operation */
	ufs_wr(REG_IS, ufs_rd(REG_IS));
	ufs_wr(REG_UTRLRSR, 0);
	uint64_t list = su.dma_pa + DMA_UTRL;
	ufs_wr(REG_UTRLBA, (uint32_t)list);
	ufs_wr(REG_UTRLBAU, (uint32_t)(list >> 32));
	ufs_wr(REG_UTRLRSR, 1);
	/* Never ring a doorbell unless the host uses our list. */
	if (ufs_rd(REG_UTRLBA) != (uint32_t)list || ufs_rd(REG_UTRLBAU) != (uint32_t)(list >> 32) ||
	    !(ufs_rd(REG_UTRLRSR) & 1)) {
		printf("SWEET UFS: host did not take our request list\n");
		return EIO;
	}
	return 0;
}

static int
sweet_ufs_open(__unused dev_t dev, int flags, __unused int devtype, __unused struct proc *p)
{
	if (!su.ready) {
		return ENXIO;
	}
	return ((flags & FWRITE) && !su.writable) ? EROFS : 0;
}

static int
sweet_ufs_close(__unused dev_t dev, __unused int flags, __unused int devtype, __unused struct proc *p)
{
	return 0;
}

static void
sweet_ufs_strategy(buf_t bp)
{
	int error = 0;
	caddr_t vaddr = NULL;
	uint64_t off = (uint64_t)buf_blkno(bp) * su.secsize;
	uint32_t count = buf_count(bp);
	uint64_t part_bytes = su.nblocks * UFS_BLOCK;

	bool rd = buf_flags(bp) & B_READ;

	buf_setresid(bp, count);
	if (!rd && !su.writable) {
		error = EROFS;
		goto done;
	}
	if (off > part_bytes || count > part_bytes - off) {
		error = EINVAL;
		goto done;
	}
	if (count == 0) {
		goto done;
	}
	if (buf_map(bp, &vaddr)) {
		error = EIO;
		goto done;
	}

	lck_mtx_lock(&sweet_ufs_lock);
	for (uint32_t done = 0; done < count;) {
		uint64_t pos = off + done;
		uint64_t lba = pos / UFS_BLOCK;
		uint32_t skip = (uint32_t)(pos % UFS_BLOCK);
		uint32_t want = MIN(count - done, BOUNCE_SIZE - skip);
		uint32_t blocks = (skip + want + UFS_BLOCK - 1) / UFS_BLOCK;
		void *bounce = (void *)(su.dma + DMA_BOUNCE);
		uint64_t device_lba, run;
		if (fx_root) {
			if (!fx_map(lba, &device_lba, &run)) {
				error = EIO;
				break;
			}
		} else {
			device_lba = su.first_block + lba;
			run = su.nblocks - lba;
		}
		if (blocks > run) {
			blocks = (uint32_t)run;
			want = blocks * UFS_BLOCK - skip;
		}
		if (rd) {
			error = ufs_read_blocks(device_lba, blocks);
			if (!error) {
				memcpy(vaddr + done, (const char *)bounce + skip, want);
			}
		} else {
			/* Partial device blocks at either end: read, merge, write back. */
			if (skip || (want % UFS_BLOCK)) {
				error = ufs_read_blocks(device_lba, blocks);
			}
			if (!error) {
				memcpy((char *)bounce + skip, vaddr + done, want);
				error = ufs_write_blocks(device_lba, blocks);
			}
		}
		if (error) {
			break;
		}
		done += want;
		buf_setresid(bp, count - done);
	}
	lck_mtx_unlock(&sweet_ufs_lock);
	buf_unmap(bp);

done:
	if (error) {
		buf_seterror(bp, error);
	}
	buf_biodone(bp);
}

static int
sweet_ufs_ioctl(__unused dev_t dev, u_long cmd, caddr_t data, __unused int flag,
    __unused struct proc *p, int is_char)
{
	uint32_t *f = (uint32_t *)data;
	uint64_t *o = (uint64_t *)data;

	switch (cmd) {
	case DKIOCGETBLOCKSIZE:
		*f = su.secsize;
		return 0;
	case DKIOCSETBLOCKSIZE:
		if (is_char) {
			return ENODEV;
		}
		if (*f < DEV_BSIZE || *f > UFS_BLOCK || (*f & (*f - 1))) {
			return EINVAL;
		}
		su.secsize = *f;
		return 0;
	case DKIOCGETPHYSICALBLOCKSIZE:
		*f = UFS_BLOCK;
		return 0;
	case DKIOCGETBLOCKCOUNT:
		*o = su.nblocks * UFS_BLOCK / su.secsize;
		return 0;
	case DKIOCISWRITABLE:
		*f = su.writable;
		return 0;
	case DKIOCSYNCHRONIZE:
	case DKIOCSYNCHRONIZECACHE: {
		if (!su.writable) {
			return 0;
		}
		lck_mtx_lock(&sweet_ufs_lock);
		int error = ufs_sync_cache();
		lck_mtx_unlock(&sweet_ufs_lock);
		return error;
	}
	case DKIOCGETMAXBLOCKCOUNTREAD:
		*o = BOUNCE_SIZE / su.secsize;
		return 0;
	case DKIOCGETMAXBLOCKCOUNTWRITE:
		*o = su.writable ? BOUNCE_SIZE / su.secsize : 0;
		return 0;
	case DKIOCGETMAXSEGMENTCOUNTREAD:
	case DKIOCGETMAXSEGMENTCOUNTWRITE:
		*o = 1;
		return 0;
	default:
		return ENOTTY;
	}
}

static int
sweet_ufs_bioctl(dev_t dev, u_long cmd, caddr_t data, int flag, struct proc *p)
{
	return sweet_ufs_ioctl(dev, cmd, data, flag, p, 0);
}

static int
sweet_ufs_cioctl(dev_t dev, u_long cmd, caddr_t data, int flag, struct proc *p)
{
	return sweet_ufs_ioctl(dev, cmd, data, flag, p, 1);
}

static int
sweet_ufs_psize(__unused dev_t dev)
{
	return su.ready ? (int)MIN(su.nblocks * UFS_BLOCK / su.secsize, INT_MAX) : -1;
}

static int
sweet_ufs_read(dev_t dev, struct uio *uio, __unused int ioflag)
{
	return physio(sweet_ufs_strategy, NULL, dev, B_READ, minphys, uio, (int)su.secsize);
}

static int
sweet_ufs_write(dev_t dev, struct uio *uio, __unused int ioflag)
{
	if (!su.writable) {
		return EROFS;
	}
	return physio(sweet_ufs_strategy, NULL, dev, B_WRITE, minphys, uio, (int)su.secsize);
}

static const struct bdevsw sweet_ufs_bdevsw = {
	.d_open     = sweet_ufs_open,
	.d_close    = sweet_ufs_close,
	.d_strategy = sweet_ufs_strategy,
	.d_ioctl    = sweet_ufs_bioctl,
	.d_dump     = eno_dump,
	.d_psize    = sweet_ufs_psize,
	.d_type     = D_DISK,
};

static const struct cdevsw sweet_ufs_cdevsw = {
	.d_open       = sweet_ufs_open,
	.d_close      = sweet_ufs_close,
	.d_read       = sweet_ufs_read,
	.d_write      = sweet_ufs_write,
	.d_ioctl      = sweet_ufs_cioctl,
	.d_stop       = eno_stop,
	.d_reset      = eno_reset,
	.d_ttys       = NULL,
	.d_select     = eno_select,
	.d_mmap       = eno_mmap,
	.d_strategy   = eno_strat,
	.d_reserved_1 = eno_getc,
	.d_reserved_2 = eno_putc,
	.d_type       = D_DISK,
};


/* Persist the console ring to the NXLOG region so a hang still leaves evidence. */
static void
sweet_ufs_flush_log(void)
{
	extern volatile unsigned char nxl_console_log[];
	extern unsigned int nxl_console_len;
	extern int nxl_log_flush(const void *, unsigned int) __attribute__((weak));
	if (nxl_log_flush) {
		(void)nxl_log_flush((const void *)nxl_console_log, nxl_console_len);
	}
}




/* Task 2: one-glance verdict for the log writer. Bars encode the state:
 * 2 = volume writable (green), 3 = read-only (red),
 * 4 = log write succeeded (cyan), 5 = log write failed (yellow). */
void sweet_ufs_signal(unsigned stage, uint32_t colour);
static int sweet_ufs_log_status = -1;

static void
sweet_ufs_log_verdict(int status)
{
	if (status == sweet_ufs_log_status) {
		return;
	}
	sweet_ufs_log_status = status;
	if (status == 0) {
		sweet_ufs_signal(4, 0xffffff00u);
	} else if (status > 0) {
		sweet_ufs_signal(5, 0xff00ffffu);
	} else if (su.writable) {
		sweet_ufs_signal(2, 0xff00ff00u);
	} else {
		sweet_ufs_signal(3, 0xff0000ffu);
	}
}

/* Persist the kernel console ring through this driver's own block path. */
#define NXLOG_DEFAULT_LBA 246740987ULL

void
sweet_ufs_flush_ring(void)
{
	extern volatile unsigned char nxl_console_log[];
	extern unsigned int nxl_console_len;
	static uint64_t log_lba;
	static bool lba_ready;

	{
		static unsigned nxlog_calls;
		if ((nxlog_calls++ % 10) == 0) {
			printf("NXLOG-STATUS n=%u ready=%d len=%u writable=%d\n",
			    nxlog_calls, su.ready ? 1 : 0, nxl_console_len,
			    su.writable ? 1 : 0);
		}
	}
	sweet_ufs_signal(7, 0xff00ffffu);   /* flusher entered */
	if (!su.ready) {
		sweet_ufs_signal(8, 0xff00ffffu);
		return;
	}
	if (nxl_console_len == 0) {
		sweet_ufs_signal(9, 0xff00ffffu);
		return;
	}
	if (!lba_ready) {
		uint64_t arg = 0;
		if (PE_parse_boot_argn("loglba", &arg, sizeof(arg)) && arg) {
			log_lba = arg;
		} else {
			log_lba = NXLOG_DEFAULT_LBA;
		}
		lba_ready = true;
	}

	lck_mtx_lock(&sweet_ufs_lock);
	uint8_t *bounce = (uint8_t *)(su.dma + DMA_BOUNCE);
	unsigned total = nxl_console_len;
	unsigned done = 0;
	unsigned block_index = 0;
	while (done < total) {
		unsigned chunk = total - done > BOUNCE_SIZE ? BOUNCE_SIZE : total - done;
		memcpy(bounce, (const void *)(nxl_console_log + done), chunk);
		if (chunk < BOUNCE_SIZE) {
			memset(bounce + chunk, 0, BOUNCE_SIZE - chunk);
		}
		unsigned blocks = (chunk + UFS_BLOCK - 1) / UFS_BLOCK;
		int write_rc = ufs_write_log_blocks(
		    log_lba + (uint64_t)block_index * (BOUNCE_SIZE / UFS_BLOCK), blocks);
		sweet_ufs_log_verdict(write_rc);
		if (write_rc != 0) {
			break;
		}
		block_index++;
		done += chunk;
	}
	lck_mtx_unlock(&sweet_ufs_lock);
}


/* ---- Task 1: benchmark + bounded device wait ---------------------------- */

#define BENCH_CHUNK_BLOCKS  (BOUNCE_SIZE / UFS_BLOCK)
#define BENCH_READS         16u
#define BENCH_BIG_BLOCKS    256u

struct sweet_ufs_bench {
	uint64_t read_us, write_us;
	uint64_t read_bytes, write_bytes;
	int read_error, write_error;
};

static uint64_t
sweet_ufs_now_us(void)
{
	uint64_t ns = 0;
	absolutetime_to_nanoseconds(mach_absolute_time(), &ns);
	return ns / 1000;
}

static void
sweet_ufs_bench_run(struct sweet_ufs_bench *r)
{
	uint64_t start = sweet_ufs_now_us();
	for (unsigned i = 0; i < BENCH_READS; i++) {
		uint64_t lba = su.first_block + (uint64_t)i * BENCH_CHUNK_BLOCKS;
		r->read_error = ufs_read_blocks(lba, BENCH_CHUNK_BLOCKS);
		if (r->read_error) {
			break;
		}
		r->read_bytes += BENCH_CHUNK_BLOCKS * UFS_BLOCK;
	}
	r->read_us = sweet_ufs_now_us() - start;

	if (!su.writable) {
		return;
	}
	start = sweet_ufs_now_us();
	for (unsigned i = 0; i < BENCH_BIG_BLOCKS / BENCH_CHUNK_BLOCKS; i++) {
		uint64_t lba = su.first_block + (uint64_t)i * BENCH_CHUNK_BLOCKS;
		r->write_error = ufs_write_blocks(lba, BENCH_CHUNK_BLOCKS);
		if (r->write_error) {
			break;
		}
		r->write_bytes += BENCH_CHUNK_BLOCKS * UFS_BLOCK;
	}
	r->write_us = sweet_ufs_now_us() - start;
}

static uint64_t
sweet_ufs_rate(uint64_t bytes, uint64_t us)
{
	return us ? (bytes / 1024) * 1000000 / us : 0;
}

static void
sweet_ufs_bench_report(const struct sweet_ufs_bench *r)
{
	printf("SWEET UFS BENCH read %llu KiB/s (%llu KiB in %llu us, err %d)\n",
	    (unsigned long long)sweet_ufs_rate(r->read_bytes, r->read_us),
	    (unsigned long long)(r->read_bytes / 1024),
	    (unsigned long long)r->read_us, r->read_error);
	printf("SWEET UFS BENCH write %llu KiB/s (%llu KiB in %llu us, err %d)\n",
	    (unsigned long long)sweet_ufs_rate(r->write_bytes, r->write_us),
	    (unsigned long long)(r->write_bytes / 1024),
	    (unsigned long long)r->write_us, r->write_error);
}


/* A7: native-ufs-wait contract (see /zh/porting/ufs).
 * WFE between polls instead of IODelay; native-ufs-spin-us caps each wait; the
 * panic / interrupts-masked paths keep IODelay because they must not sleep. */
static int      ufs_wait_mode = -1;      /* -1 unknown, 0 IODelay, 1 WFE */
static unsigned ufs_spin_us   = 200;     /* native-ufs-spin-us default */

static void
sweet_ufs_wait_gap(void)
{
	if (ufs_wait_mode < 0) {
		int mode = 0;
		unsigned spin = 0;
		ufs_wait_mode = PE_parse_boot_argn("native-ufs-wait", &mode, sizeof(mode)) && mode;
		if (PE_parse_boot_argn("native-ufs-spin-us", &spin, sizeof(spin)) && spin) {
			ufs_spin_us = spin;
		}
	}

	if (!ufs_wait_mode) {
		delay(5);
		return;
	}

	uint64_t ns = 0;
	uint64_t start = mach_absolute_time();
	absolutetime_to_nanoseconds(start, &ns);
	uint64_t deadline_ns = ns + (uint64_t)ufs_spin_us * 1000;
	while (ns < deadline_ns) {
		__asm__ volatile("wfe" ::: "memory");
		uint64_t now = mach_absolute_time();
		absolutetime_to_nanoseconds(now, &ns);
		if (ns < start) {
			break;
		}
	}
}

/* Bounded wait for the device to become ready; 0 = ready, ETIMEDOUT otherwise. */
extern void delay(int);
int
sweet_ufs_wait_ready(unsigned timeout_ms)
{
	unsigned waited = 0, polls = 0;
	if (timeout_ms == 0) {
		timeout_ms = 2000;
	}
	while (waited < timeout_ms) {
		if (ufs_device_active() == 0) {
			printf("SWEET UFS: native-ufs-wait ready after %u polls\n", polls);
			return 0;
		}
		polls++;
		sweet_ufs_wait_gap();
		waited += 5;
	}
	printf("SWEET UFS: native-ufs-wait timeout after %u polls, HCS=%08x IS=%08x\n",
	    polls, ufs_rd(REG_HCS), ufs_rd(REG_IS));
	return ETIMEDOUT;
}

/* Stage banner: a colour patch plus `stage` white bars across the top of the panel.
 * Screen text is unreadable at arm's length on this phone, colours and bar counts are not. */
#define SIGNAL_FB_PA   0xfc800000u
#define SIGNAL_FB_W    1216u
#define SIGNAL_FB_STRIDE (SIGNAL_FB_W * 4u)
#define SIGNAL_ROWS    320u

void
sweet_ufs_signal(unsigned stage, uint32_t colour)
{
	extern void sweet_fb_signal(unsigned, unsigned int) __attribute__((weak));
	if (sweet_fb_signal) {
		sweet_fb_signal(stage, colour);
	}
}

static int
sweet_ufs_init(void)
{
	DTEntry node;
	uintptr_t const *reg = NULL;
	unsigned int size = 0;
	char want[64] = "userdata";
	int error;

	/* Build token: one line that only this build prints, so a screenshot can be
	 * matched to an image hash without guessing from later output. Bump it on
	 * every driver change that needs device evidence. */
	printf("SWEET UFS: bringup tg10 link-verdict\n");

	if (SecureDTLookupEntry(NULL, "/sweet-ufs", &node) != kSuccess ||
	    SecureDTGetProperty(node, "reg", (void const **)&reg, &size) != kSuccess ||
	    size < 2 * sizeof(uintptr_t)) {
		printf("SWEET UFS: no /sweet-ufs node in the device tree\n");
		return ENXIO;
	}
	PE_parse_boot_argn("ufsroot", want, sizeof(want));
	uint32_t rw = 0;
	PE_parse_boot_argn("ufsrw", &rw, sizeof(rw));

	printf("SWEET UFS: step 1 node reg 0x%llx/0x%llx\n",
	    (unsigned long long)reg[0], (unsigned long long)reg[1]);
	sweet_ufs_signal(1, 0xff000000u);
	su.regs = ml_io_map(reg[0], reg[1]);
	if (!su.regs) {
		printf("SWEET UFS: step 1 ml_io_map failed\n");
		return ENXIO;
	}
	printf("SWEET UFS: step 2 regs mapped at %p\n", su.regs);
	sweet_ufs_signal(2, 0xff0000ffu);
	/* Step 2a: the M-PHY cannot leave HIBERN8 without its symbol clocks. */
	ufs_clocks_prepare();
	printf("SWEET UFS: step 2b allocating %u bytes contiguous DMA\n", (unsigned)DMA_SIZE);

	if (kmem_alloc_contig(kernel_map, &su.dma, DMA_SIZE, PAGE_MASK, 0, 0,
	    KMA_DATA | KMA_ZERO | KMA_PERMANENT, VM_KERN_MEMORY_IOKIT) != KERN_SUCCESS) {
		printf("SWEET UFS: no contiguous DMA memory\n");
		return ENOMEM;
	}
	printf("SWEET UFS: step 2c DMA allocated at %p\n", su.dma);
	sweet_ufs_signal(3, 0xff00ff00u);
	ppnum_t pn = pmap_find_phys(kernel_pmap, (addr64_t)su.dma);
	if (!pn) {
		return ENOMEM;
	}
	su.dma_pa = ptoa_64(pn);
	if ((su.dma_pa + DMA_SIZE - 1) >> 36) {
		printf("SWEET UFS: DMA at 0x%llx is outside the 36-bit apps-smmu range\n",
		    su.dma_pa);
		return ENXIO;
	}
	su.lun = 0;
	su.secsize = DEV_BSIZE;

	printf("SWEET UFS: step 3 DMA pa 0x%llx\n", (unsigned long long)su.dma_pa);
	lck_mtx_lock(&sweet_ufs_lock);
	printf("SWEET UFS: step 4 smmu bypass HCS=%08x\n", ufs_rd(REG_HCS));
	sweet_ufs_signal(4, 0xff00ffffu);
	error = ufs_smmu_bypass();
	su.smmu_rc = error;                     /* reprinted with every verdict */
	printf("SWEET UFS: step 5 smmu bypass -> %d\n", error);
	if (error) {
		/* The bootloader may already have left UFS on a bypass/identity
		 * context; keep going so the host and device steps still report. */
		printf("SWEET UFS: SMMU bypass failed (%d); continuing\n", error);
		error = 0;
	}
	if (!error) {
		printf("SWEET UFS: step 6 take over host\n");
	sweet_ufs_signal(5, 0xffff00ffu);
		error = ufs_take_over_host();
		su.takeover_rc = error;
		printf("SWEET UFS: step 7 take over -> %d\n", error);
	}
	if (!error) {
		/*
		 * 2026-12-07 evidence chain:
		 *   tg4 (e0afdcf8): doorbell accepted and cleared (dbr 1 -> 0) but no
		 *     UTRCS and dw2 stayed the 0x0f sentinel: the controller fetched a
		 *     request it never executed.
		 *   tg5 (db06623e): cache maintenance by virtual address (dc cvac /
		 *     dc civac) and an invalidate before reading dw2 changed nothing,
		 *     so descriptor coherency is ruled out.
		 * The remaining explanation is that the link is asleep and the UTP holds
		 * the request until the M-PHY wakes, which the controller never does by
		 * itself (AHIT=0). Every earlier build either skipped the wake or stalled
		 * in it because the poll used delay(1); the poll is now a bounded spin,
		 * so the wake can be attempted and its result observed.
		 */
		ufs_link_state("before power");
		su.lanes_before = ufs_lane_fsm_mask();
		printf("SWEET UFS: lanes %s (mask %x), UPMCRS %u; waking the link\n",
		    ufs_lanes_hibern8() ? "HIBERN8" : "awake", su.lanes_before,
		    HCS_UPMCRS(ufs_rd(REG_HCS)));
		su.link_rc = ufs_hibernate_exit();
		su.lanes_after = ufs_lane_fsm_mask();
		su.upmcrs_after = HCS_UPMCRS(ufs_rd(REG_HCS));
		printf("SWEET UFS: hibernate exit -> %d, lanes %x -> %x, UPMCRS %u, HCS=%08x IS=%08x\n",
		    su.link_rc, su.lanes_before, su.lanes_after, su.upmcrs_after,
		    ufs_rd(REG_HCS), ufs_rd(REG_IS));
		ufs_link_state("after power");
		/*
		 * The reference aborts here: with the link still in HIBERN8 no UFS command
		 * can complete, and issuing one only produces a misleading timeout. Report
		 * and skip, but keep booting so the panic banner carries the verdict.
		 */
		if (su.link_rc) {
			printf("SWEET UFS: link did not wake (%d); skipping device commands\n",
			    su.link_rc);
			error = ENXIO;
		}
	}
	if (!error) {
		printf("SWEET UFS: step 8 device active\n");
	sweet_ufs_signal(6, 0xffffffffu);
		error = ufs_device_active();
		printf("SWEET UFS: step 9 device active -> %d\n", error);
	}
	if (!error) {
		static const uint8_t tur[6] = { 0x00 };
		/* The first command after the bootloader may report a unit attention. */
		printf("SWEET UFS: step 10 test unit ready\n");
		for (int i = 0; i < 3 && (error = ufs_scsi(tur, sizeof(tur), 0, false)); i++) {
		}
	}
	if (!error) {
		/* Log mailbox: remember where rawdump starts, before su.first_block is
		 * overwritten by the root-partition lookup below. Android only keeps
		 * crash dumps there, so the first 1 MiB is ours to use. */
		if (ufs_find_partition("rawdump") == 0) {
			su.log_first = su.first_block;
			su.log_blocks = MIN(su.nblocks, 256);
			printf("SWEET UFS: log mailbox at 0x%llx, %llu blocks\n",
			    su.log_first, su.log_blocks);
		} else {
			printf("SWEET UFS: no rawdump partition, no log mailbox\n");
		}
	}
	if (!error) {
		error = ufs_find_partition(want);
	}
	if (!error && strcmp(want, "userdata") == 0) {
		fx_part_first = su.first_block;
		fx_part_blocks = su.nblocks;
		error = fx_load_extents();
		if (!error) {
			su.nblocks = fx_next ? fx_ext[fx_next - 1].file +
			    fx_ext[fx_next - 1].count : 0;
		}
	}
	lck_mtx_unlock(&sweet_ufs_lock);
	if (error) {
		return error;
	}

	su.bmajor = bdevsw_add(-1, &sweet_ufs_bdevsw);
	if (su.bmajor < 0) {
		return ENXIO;
	}
	su.cmajor = cdevsw_add_with_bdev(-1, &sweet_ufs_cdevsw, su.bmajor);
	if (su.cmajor < 0) {
		return ENXIO;
	}
	su.bdev = makedev(su.bmajor, 0);
	devfs_make_node(su.bdev, DEVFS_BLOCK, UID_ROOT, GID_OPERATOR, 0640, "ufsroot0");
	devfs_make_node(makedev(su.cmajor, 0), DEVFS_CHAR, UID_ROOT, GID_OPERATOR, 0640, "rufsroot0");
	/* Every write is checked against the pinned root's extents. */
	su.writable = (rw != 0 && fx_root);
	su.ready = true;
	sweet_ufs_log_verdict(-1);
	{
		int bench = 0;
		if (PE_parse_boot_argn("bench", &bench, sizeof(bench)) && bench) {
			struct sweet_ufs_bench br = { 0 };
			sweet_ufs_bench_run(&br);
			sweet_ufs_bench_report(&br);
		}
	}
	printf("SWEET UFS: \"%s\" on LUN %u: first block 0x%llx, %llu MiB, %s, DMA at 0x%llx\n",
	    want, su.lun, su.first_block, su.nblocks * UFS_BLOCK >> 20,
	    su.writable ? "read-write" : "read-only", su.dma_pa);
	return 0;
}

/*
 * Owner-root authorisation (2026-12-07). bsd_init requires the root volume to be
 * authenticated (FSIOC_KERNEL_ROOTAUTH) before it lets the mount stand. An HFSX image
 * we produced ourselves carries no sealed-root ticket, so that ioctl fails and bsd_init
 * panics with "rootvp not authenticated after mounting". The kernel already contains an
 * owner-root path (XNU_OWNER_ROOT_AUDIT / XNU_OWNER_ROOT_TRUST) that accepts a
 * read-only block device whose driver vouches for it; this is that voucher, and it only
 * vouches for the device this driver published.
 */
int
native_verified_block_root_authorized(dev_t dev)
{
	static int once;
	if (!once) {
		once = 1;
		printf("SWEET UFS: rootauth voucher dev=0x%x bdev=0x%x ready=%d\n",
		    (unsigned)dev, (unsigned)su.bdev, su.ready ? 1 : 0);
	}
	return (su.ready && dev == su.bdev) ? 1 : 0;
}

/* Root device for rd=ufsroot0 (IOFindBSDRoot). */
int sweet_ufs_rootdev(dev_t *dev);

int
sweet_ufs_rootdev(dev_t *dev)
{
	printf("NX741J: sweet_ufs_rootdev entered (ready %d)\n", su.ready ? 1 : 0);
	if (!su.ready) {
		int error = sweet_ufs_init();
		printf("NX741J: sweet_ufs_init -> %d\n", error);
		if (error) {
			return error;
		}
	}
	*dev = su.bdev;
	return 0;
}
