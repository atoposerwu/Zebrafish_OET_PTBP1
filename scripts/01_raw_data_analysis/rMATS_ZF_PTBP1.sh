#!/bin/bash
#-----------SLURM Parameters--------
#SBATCH -p normal
#SBATCH -N 1
#SBATCH -n 1
#SBATCH --cpus-per-task=8
#SBATCH --mem=64g
#SBATCH --array=0-11%3
#SBATCH --mail-user=sijie3@illinois.edu
#SBATCH --mail-type=ALL
#SBATCH -J rMATS_ZF_PTBP1
#SBATCH -o rMATS_%A_%a.out
#SBATCH -e rMATS_%A_%a.err

set -euo pipefail

# ----------------Load Modules--------------------
module purge
module load rMATS-turbo/4.1.1-IGB-gcc-8.2.0-Python-3.7.2

# ----------------Verify Environment-------------
echo "======================================"
echo "Environment information"
echo "======================================"

module list

echo "Python:"
python --version

echo "rMATS:"
command -v rmats.py

echo "SAMtools:"
if command -v samtools >/dev/null 2>&1; then
    samtools --version | head -n 1
else
    echo "ERROR: SAMtools is not available."
    exit 1
fi

# ----------------Set Directories-----------------
PROJECT_DIR="/home/n-z/sijie3/data/ZF_PTBP1/data_Nov2026"
WORKDIR="${PROJECT_DIR}/6_rMATS"

GTF="/home/n-z/sijie3/genome_data/ZF_Tu_2017/danRer11.ensGene.gtf"

# ----------------Set Parameters------------------
THREADS="${SLURM_CPUS_PER_TASK:-8}"
READ_LENGTH=124

# ----------------Define Comparisons--------------
COMPARISONS=(
    total_oo_genotype
    total_256cell_genotype
    total_ctl_development
    total_brb_development

    fraction_ctl_oo
    fraction_brb_oo
    fraction_ctl_256cell
    fraction_brb_256cell

    genotype_oo_p
    genotype_oo_s
    genotype_256cell_p
    genotype_256cell_s
)

COMPARISON="${COMPARISONS[$SLURM_ARRAY_TASK_ID]}"

COMP_DIR="${WORKDIR}/${COMPARISON}"

B1="${COMP_DIR}/b1.txt"
B2="${COMP_DIR}/b2.txt"

OUTDIR="${COMP_DIR}/output_rmats"

# Use a unique temporary directory for each array task
TMPDIR="${COMP_DIR}/tmp_rmats_${SLURM_JOB_ID}_${SLURM_ARRAY_TASK_ID}"

# ----------------Check Input Files---------------
if [[ ! -s "${B1}" || ! -s "${B2}" ]]; then
    echo "ERROR: Missing rMATS input files for ${COMPARISON}"
    exit 1
fi

if [[ ! -s "${GTF}" ]]; then
    echo "ERROR: GTF file not found: ${GTF}"
    exit 1
fi

# ----------------Validate BAM Paths--------------
for BAM_LIST in "${B1}" "${B2}"; do

    IFS=',' read -r -a BAM_FILES < "${BAM_LIST}"

    if [[ ${#BAM_FILES[@]} -ne 4 ]]; then
        echo "ERROR: Expected 4 BAM files in ${BAM_LIST}"
        echo "Found: ${#BAM_FILES[@]}"
        exit 1
    fi

    for BAM in "${BAM_FILES[@]}"; do

        if [[ ! -s "${BAM}" ]]; then
            echo "ERROR: BAM not found: ${BAM}"
            exit 1
        fi

        if ! samtools quickcheck -q "${BAM}"; then
            echo "ERROR: Invalid BAM: ${BAM}"
            exit 1
        fi

    done

done

echo "All BAM files passed validation."

# ----------------Prepare Output------------------
mkdir -p "${COMP_DIR}"

# Skip completed comparisons
if [[ -s "${OUTDIR}/SE.MATS.JC.txt" ]]; then
    echo "SKIPPING: Existing rMATS output detected."
    echo "Comparison: ${COMPARISON}"
    exit 0
fi

# Remove incomplete output from previous runs
rm -rf "${OUTDIR}"

# Create output and temporary directories
mkdir -p "${OUTDIR}" "${TMPDIR}"

# Remove temporary files only after successful completion
cleanup_success() {
    rm -rf "${TMPDIR}"
}

# ----------------Print Job Information-----------
echo "======================================"
echo "rMATS-turbo Analysis"
echo "======================================"
echo "Job ID: ${SLURM_JOB_ID}"
echo "Array task ID: ${SLURM_ARRAY_TASK_ID}"
echo "Node: $(hostname)"
echo "Comparison: ${COMPARISON}"
echo "Group 1: ${B1}"
echo "Group 2: ${B2}"
echo "GTF: ${GTF}"
echo "Read length: ${READ_LENGTH}"
echo "Threads: ${THREADS}"
echo "Output directory: ${OUTDIR}"
echo "Temporary directory: ${TMPDIR}"
echo "Start time: $(date)"
echo "======================================"

# ----------------Run rMATS-----------------------
rmats.py \
    --b1 "${B1}" \
    --b2 "${B2}" \
    --gtf "${GTF}" \
    --od "${OUTDIR}" \
    --tmp "${TMPDIR}" \
    -t paired \
    --readLength "${READ_LENGTH}" \
    --variable-read-length \
    --nthread "${THREADS}"

# ----------------Check Output--------------------
if [[ ! -s "${OUTDIR}/SE.MATS.JC.txt" ]]; then
    echo "ERROR: Expected rMATS output not found."
    echo "Temporary files retained at: ${TMPDIR}"
    exit 1
fi

# ----------------Clean Temporary Files-----------
cleanup_success

# ----------------Summary-------------------------
echo "======================================"
echo "rMATS completed successfully"
echo "Comparison: ${COMPARISON}"
echo "Output directory: ${OUTDIR}"
echo "End time: $(date)"
echo "======================================"

